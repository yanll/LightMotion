#define NOMINMAX
#include "LoopbackCapture.h"
#include <windows.h>
#include <audioclient.h>
#include <mmdeviceapi.h>
#include <ksmedia.h>
#include <wrl/client.h>
#include <algorithm>
#include <cmath>
#include <complex>
#include <cstdint>
#include <cstring>
#include <vector>

using Microsoft::WRL::ComPtr;
namespace {
constexpr int kSize=2048;
constexpr float kPi=3.14159265358979323846f;
float clamp(float v,float lo,float hi){return std::max(lo,std::min(v,hi));}
float follow(float old,float value,float dt,float attack=0.025f,float release=0.19f){return old+(value-old)*(1-std::exp(-dt/(value>old?attack:release)));}

class Analyzer {
    std::array<float,kSize> samples{},window{};
    std::array<float,1024> power{};
    std::array<float,32> previous{},smoothed{};
    std::array<float,4> levels{};
    size_t cursor=0,total=0,since=0;
    float normalization=0,fluxAverage=0.02f,bassAverage=0,previousBass=0,beat=0;
    double lastTime=0,lastOnset=-1;
public:
    Analyzer(){float sum=0;for(int i=0;i<kSize;i++){window[i]=0.5f-0.5f*std::cos(2*kPi*i/(kSize-1));sum+=window[i];}normalization=2/sum;}
    void add(float sample){samples[cursor]=clamp(std::isfinite(sample)?sample:0,-8,8);cursor=(cursor+1)%kSize;total=std::min(total+1,size_t(kSize));since++;}
    bool ready() const{return total==kSize&&since>=512;}
    AudioFeatures analyze(float rate,double now){
        since=0;
        float dt=lastTime>0?clamp(float(now-lastTime),0.001f,0.2f):1.0f/60;
        lastTime=now;
        std::array<std::complex<float>,kSize> fft{};
        float rms=0;
        for(int i=0;i<kSize;i++){float value=samples[(cursor+i)%kSize];rms+=value*value;fft[i]={value*window[i],0};}
        rms=std::sqrt(rms/kSize);
        for(int i=1,j=0;i<kSize;i++){int bit=kSize>>1;for(;j&bit;bit>>=1)j^=bit;j^=bit;if(i<j)std::swap(fft[i],fft[j]);}
        for(int len=2;len<=kSize;len*=2){auto step=std::polar(1.0f,-2*kPi/len);for(int base=0;base<kSize;base+=len){auto rot=std::complex<float>(1,0);for(int j=0;j<len/2;j++){auto a=fft[base+j],b=fft[base+j+len/2]*rot;fft[base+j]=a+b;fft[base+j+len/2]=a-b;rot*=step;}}}
        for(int i=0;i<1024;i++)power[i]=std::norm(fft[i]);
        float db=20*std::log10(std::max(rms,0.000001f));
        float gate=clamp((db+68)/12,0,1);
        auto magnitude=[&](double low,double high){int lo=std::max(1,std::min(1023,int(low/rate*kSize)));int hi=std::max(lo,std::min(1023,int(high/rate*kSize)));float sum=0;for(int i=lo;i<=hi;i++)sum+=power[i];return std::sqrt(std::max(0.0f,sum))*normalization;};
        auto compress=[&](float value){return clamp((20*std::log10(std::max(value,0.000001f))+62)/52,0,1)*gate;};
        AudioFeatures result;result.timestamp=now;
        result.rawLevels={compress(rms),compress(magnitude(35,220)),compress(magnitude(220,2500)),compress(magnitude(2500,std::min(14000.0,double(rate)*0.48)))};
        for(int i=0;i<4;i++){levels[i]=follow(levels[i],result.rawLevels[i],dt);result.levels[i]=levels[i];}
        float flux=0;
        for(int i=0;i<32;i++){
            double low=35*std::pow(400.0,double(i)/32),high=35*std::pow(400.0,double(i+1)/32);
            float value=compress(magnitude(low,std::min(high,double(rate)*0.48)));
            flux+=std::max(0.0f,value-previous[i])*value*value;
            previous[i]=value;smoothed[i]=follow(smoothed[i],value,dt,0.016f,0.16f);result.spectrum[i]=smoothed[i];
        }
        for(int i=0;i<256;i++){
            double low=35*std::pow(400.0,double(i)/256),high=35*std::pow(400.0,double(i+1)/256);
            result.detailedSpectrum[i]=compress(magnitude(low,std::min(high,double(rate)*0.48)));
        }
        flux/=32;
        bool onset=db>-58&&now-lastOnset>0.19&&
            (flux>std::max(0.035f,fluxAverage*1.85f)||(result.rawLevels[1]>bassAverage+0.17f&&result.rawLevels[1]>previousBass+0.055f&&result.rawLevels[1]>0.32f));
        if(onset){beat=1;lastOnset=now;}else beat*=std::exp(-dt/0.17f);
        fluxAverage=follow(fluxAverage,flux,dt,0.7f,0.7f);
        bassAverage=follow(bassAverage,result.rawLevels[1],dt,0.35f,0.35f);
        previousBass=result.rawLevels[1];result.beat=beat;return result;
    }
};

struct SampleFormat {int channels=0,bits=0,bytes=0;bool floating=false;};
bool formatOf(const WAVEFORMATEX* wave,SampleFormat& format){
    if(!wave->nChannels||wave->nBlockAlign%wave->nChannels)return false;
    format.channels=wave->nChannels;format.bits=wave->wBitsPerSample;format.bytes=wave->nBlockAlign/wave->nChannels;
    WORD tag=wave->wFormatTag;
    if(tag==WAVE_FORMAT_EXTENSIBLE&&wave->cbSize>=22){auto ext=reinterpret_cast<const WAVEFORMATEXTENSIBLE*>(wave);tag=ext->SubFormat==KSDATAFORMAT_SUBTYPE_IEEE_FLOAT?WAVE_FORMAT_IEEE_FLOAT:ext->SubFormat==KSDATAFORMAT_SUBTYPE_PCM?WAVE_FORMAT_PCM:0;}
    format.floating=tag==WAVE_FORMAT_IEEE_FLOAT;
    return format.channels>0&&format.bytes>0&&((format.floating&&format.bits==32&&format.bytes==4)||(tag==WAVE_FORMAT_PCM&&format.bits==format.bytes*8&&(format.bits==16||format.bits==24||format.bits==32)));
}
float sampleAt(const BYTE* p,const SampleFormat& format){
    if(format.floating){float value;std::memcpy(&value,p,4);return std::isfinite(value)?value:0;}
    if(format.bits==16){int16_t value;std::memcpy(&value,p,2);return value/32768.0f;}
    if(format.bits==24){int32_t value=int32_t(uint32_t(p[0])|(uint32_t(p[1])<<8)|(uint32_t(p[2])<<16));if(value&0x800000)value|=~0xffffff;return value/8388608.0f;}
    int32_t value;std::memcpy(&value,p,4);return value/2147483648.0f;
}
}

LoopbackCapture::~LoopbackCapture(){stop();}
void LoopbackCapture::start(){stop();captureFailed=false;stopping=false;worker=std::thread(&LoopbackCapture::run,this);}
void LoopbackCapture::stop(){stopping=true;if(worker.joinable())worker.join();captureFailed=false;std::lock_guard<std::mutex> guard(lock);features={};}
AudioFeatures LoopbackCapture::latest() const{std::lock_guard<std::mutex> guard(lock);return features;}
void LoopbackCapture::run(){
    HRESULT initialized=CoInitializeEx(nullptr,COINIT_MULTITHREADED);
    if(FAILED(initialized)){captureFailed=true;return;}
    while(!stopping){
        ComPtr<IMMDeviceEnumerator> devices;ComPtr<IMMDevice> output;ComPtr<IAudioClient> client;ComPtr<IAudioCaptureClient> capture;
        WAVEFORMATEX* wave=nullptr;SampleFormat format;
        HRESULT hr=CoCreateInstance(__uuidof(MMDeviceEnumerator),nullptr,CLSCTX_ALL,IID_PPV_ARGS(&devices));
        if(SUCCEEDED(hr))hr=devices->GetDefaultAudioEndpoint(eRender,eMultimedia,&output);
        if(SUCCEEDED(hr))hr=output->Activate(__uuidof(IAudioClient),CLSCTX_ALL,nullptr,reinterpret_cast<void**>(client.GetAddressOf()));
        if(SUCCEEDED(hr))hr=client->GetMixFormat(&wave);
        if(SUCCEEDED(hr)&&!formatOf(wave,format))hr=E_INVALIDARG;
        if(SUCCEEDED(hr))hr=client->Initialize(AUDCLNT_SHAREMODE_SHARED,AUDCLNT_STREAMFLAGS_LOOPBACK,0,0,wave,nullptr);
        if(SUCCEEDED(hr))hr=client->GetService(IID_PPV_ARGS(&capture));
        if(SUCCEEDED(hr))hr=client->Start();
        if(SUCCEEDED(hr)){
            captureFailed=false;Analyzer analyzer;double lastPacket=GetTickCount64()/1000.0,lastDeviceCheck=lastPacket;
            while(!stopping){
                UINT32 count=0;hr=capture->GetNextPacketSize(&count);if(FAILED(hr))break;
                while(count){
                    BYTE* data=nullptr;UINT32 frames=0;DWORD flags=0;
                    hr=capture->GetBuffer(&data,&frames,&flags,nullptr,nullptr);if(FAILED(hr))break;
                    int selectedChannel=0;
                    if(!(flags&AUDCLNT_BUFFERFLAGS_SILENT)&&format.channels>1){
                        float best=0;
                        for(int channel=0;channel<format.channels;channel++){
                            float energy=0;
                            for(UINT32 i=0;i<frames;i++){float value=sampleAt(data+(size_t(i)*format.channels+channel)*format.bytes,format);energy+=value*value;}
                            if(energy>best){best=energy;selectedChannel=channel;}
                        }
                    }
                    for(UINT32 i=0;i<frames;i++){
                        float mono=flags&AUDCLNT_BUFFERFLAGS_SILENT?0:sampleAt(data+(size_t(i)*format.channels+selectedChannel)*format.bytes,format);
                        analyzer.add(mono);
                        if(analyzer.ready()){auto next=analyzer.analyze(float(wave->nSamplesPerSec),GetTickCount64()/1000.0);std::lock_guard<std::mutex> guard(lock);features=next;}
                    }
                    capture->ReleaseBuffer(frames);
                    lastPacket=GetTickCount64()/1000.0;
                    hr=capture->GetNextPacketSize(&count);if(FAILED(hr))break;
                }
                if(FAILED(hr))break;
                // Some drivers stop producing packets when silent; decay with explicit zero input.
                if(GetTickCount64()/1000.0-lastPacket>0.15){for(int i=0;i<512;i++)analyzer.add(0);if(analyzer.ready()){auto next=analyzer.analyze(float(wave->nSamplesPerSec),GetTickCount64()/1000.0);std::lock_guard<std::mutex> guard(lock);features=next;}}
                double now=GetTickCount64()/1000.0;
                if(now-lastDeviceCheck>1){
                    lastDeviceCheck=now;ComPtr<IMMDevice> current;LPWSTR oldId=nullptr,newId=nullptr;
                    hr=devices->GetDefaultAudioEndpoint(eRender,eMultimedia,&current);
                    if(SUCCEEDED(hr))hr=output->GetId(&oldId);
                    if(SUCCEEDED(hr))hr=current->GetId(&newId);
                    bool changed=SUCCEEDED(hr)&&wcscmp(oldId,newId)!=0;
                    if(oldId)CoTaskMemFree(oldId);if(newId)CoTaskMemFree(newId);
                    if(changed)hr=AUDCLNT_E_DEVICE_INVALIDATED;
                    if(FAILED(hr))break;
                }
                Sleep(10);
            }
            client->Stop();
        }
        if(wave)CoTaskMemFree(wave);
        {std::lock_guard<std::mutex> guard(lock);features={};}
        if(!stopping){captureFailed=true;for(int i=0;i<50&&!stopping;i++)Sleep(10);}
    }
    CoUninitialize();
}
