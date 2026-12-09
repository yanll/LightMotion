#define NOMINMAX
#include "D3D12Renderer.h"
#include "../effects.generated.h"
#include <d3d12.h>
#include <dxgi1_6.h>
#include <d3dcompiler.h>
#include <wrl/client.h>
#include <array>
#include <stdexcept>
#include <string>
#include <algorithm>
#include <cstring>
#include <cmath>
using Microsoft::WRL::ComPtr;
static void check(HRESULT h,const char* what) {if(FAILED(h))throw std::runtime_error(std::string(what)+" (HRESULT "+std::to_string(static_cast<unsigned>(h))+")");}
static float clamp(float v,float lo,float hi){return std::max(lo,std::min(v,hi));}
static float gain(float level,float sensitivity){float x=clamp(level,0,1),s=clamp(sensitivity,0.5f,2.5f);return x*s/(1+(s-1)*x);}
struct Frame {ComPtr<ID3D12CommandAllocator> allocator;ComPtr<ID3D12Resource> target,spectrum;float* spectrumData=nullptr;UINT64 fence=0;};
struct D3D12Renderer::Impl {
    ComPtr<ID3D12Device> device;
    ComPtr<ID3D12CommandQueue> queue;
    ComPtr<IDXGISwapChain3> swap;
    ComPtr<ID3D12DescriptorHeap> rtvHeap;
    ComPtr<ID3D12GraphicsCommandList> commands;
    ComPtr<ID3D12RootSignature> root;
    std::array<ComPtr<ID3D12Resource>,6> backgroundPixels;
    size_t selectedEffect=0;
    ComPtr<ID3D12PipelineState> pipeline;
    std::array<ComPtr<ID3D12PipelineState>,kEffects.size()> pipelines;
    ComPtr<ID3D12Fence> fence;
    std::array<Frame,2> frames;
    HANDLE fenceEvent=nullptr;
    HANDLE latency=nullptr;
    UINT64 nextFence=1;
    UINT stride=0,width=1,height=1;
    std::array<float,4> audioLevels{},releaseSpeed{3,3,3,3},average{},peak{0.06f,0.06f,0.06f,0.06f};
    std::array<float,288> spectrum{};
    float beat=0,drive=0;
    void resetAudio(){audioLevels={};releaseSpeed={3,3,3,3};average={};peak={0.06f,0.06f,0.06f,0.06f};spectrum={};beat=0;}
    void updateAudio(bool enabled,float sensitivity,const AudioFeatures& source,float dt){
        if(!enabled){resetAudio();return;}
        dt=clamp(dt,0,0.1f);
        const bool stale=source.timestamp==0||GetTickCount64()/1000.0-source.timestamp>0.25;
        const bool ring=std::strcmp(kEffects[selectedEffect].id,"aurora")!=0;
        for(int i=0;i<4;i++){
            float value=stale?0:(ring?source.rawLevels[i]:source.levels[i]);
            float target;
            if(ring){
                average[i]+=(value-average[i])*(1-std::exp(-dt/0.35f));
                float accent=std::max(0.0f,value-average[i]);
                peak[i]=std::max(0.06f,std::max(accent,peak[i]*std::exp(-dt/0.8f)));
                target=1.35f*(0.35f*gain(value,sensitivity)+0.65f*gain(accent/(0.06f+peak[i]),sensitivity));
                if(target>=audioLevels[i]){releaseSpeed[i]=3;float attack=0.016f-0.008f*clamp(target/1.35f,0,1);audioLevels[i]+=(target-audioLevels[i])*(1-std::exp(-dt/attack));}
                else{float step=releaseSpeed[i]*dt+22.5f*dt*dt;releaseSpeed[i]+=45*dt;audioLevels[i]=std::max(target,audioLevels[i]-step);}
            }else{target=std::min(1.35f,value*sensitivity);releaseSpeed[i]=3;audioLevels[i]+=(target-audioLevels[i])*(1-std::exp(-dt/0.028f));}
        }
        beat=stale?beat*std::exp(-dt/0.13f):(ring?gain(source.beat,sensitivity):std::min(1.0f,source.beat*sensitivity));
        for(int i=0;i<32;i++){
            float value=stale?0:source.spectrum[i];
            if(ring)spectrum[i]=value;
            else spectrum[i]+=(std::min(1.25f,value*sensitivity)-spectrum[i])*(1-std::exp(-dt/0.028f));
        }
        for(int i=0;i<256;i++){
            float target=stale?0:gain(source.detailedSpectrum[i],sensitivity);
            float tau=target>spectrum[32+i]?0.008f:0.045f;
            spectrum[32+i]+=(target-spectrum[32+i])*(1-std::exp(-dt/tau));
        }
        drive+=dt*(audioLevels[0]*1.5f+audioLevels[1]*2+beat*1.4f);
    }
    void wait(UINT64 value) {
        if(value && fence->GetCompletedValue()<value){check(fence->SetEventOnCompletion(value,fenceEvent),"Fence event");WaitForSingleObject(fenceEvent,INFINITE);}
    }
    void targets() {
        auto handle=rtvHeap->GetCPUDescriptorHandleForHeapStart();
        for(UINT i=0;i<frames.size();i++){check(swap->GetBuffer(i,IID_PPV_ARGS(&frames[i].target)),"Swap buffer");device->CreateRenderTargetView(frames[i].target.Get(),nullptr,handle);handle.ptr+=stride;}
    }
public:
    ~Impl() {if(queue&&fence){queue->Signal(fence.Get(),nextFence);wait(nextFence);}if(latency)CloseHandle(latency);if(fenceEvent)CloseHandle(fenceEvent);}
    HANDLE frameReady() const {return latency;}
    void init(HWND hwnd,UINT w,UINT h) {
        width=std::max(w,1u);height=std::max(h,1u);
        ComPtr<IDXGIFactory4> factory;check(CreateDXGIFactory2(0,IID_PPV_ARGS(&factory)),"DXGI factory");
        for(UINT index=0;;index++) {
            ComPtr<IDXGIAdapter1> adapter;
            if(factory->EnumAdapters1(index,&adapter)==DXGI_ERROR_NOT_FOUND)break;
            DXGI_ADAPTER_DESC1 desc;adapter->GetDesc1(&desc);
            if(!(desc.Flags&DXGI_ADAPTER_FLAG_SOFTWARE)&&SUCCEEDED(D3D12CreateDevice(adapter.Get(),D3D_FEATURE_LEVEL_11_0,IID_PPV_ARGS(&device))))break;
        }
        if(!device)throw std::runtime_error("No hardware Direct3D 12 GPU available");
        D3D12_COMMAND_QUEUE_DESC qc{};qc.Type=D3D12_COMMAND_LIST_TYPE_DIRECT;check(device->CreateCommandQueue(&qc,IID_PPV_ARGS(&queue)),"Command queue");
        DXGI_SWAP_CHAIN_DESC1 sc{};sc.Width=width;sc.Height=height;sc.Format=DXGI_FORMAT_R8G8B8A8_UNORM;sc.SampleDesc.Count=1;sc.BufferUsage=DXGI_USAGE_RENDER_TARGET_OUTPUT;sc.BufferCount=2;sc.SwapEffect=DXGI_SWAP_EFFECT_FLIP_DISCARD;sc.Flags=DXGI_SWAP_CHAIN_FLAG_FRAME_LATENCY_WAITABLE_OBJECT;
        ComPtr<IDXGISwapChain1> chain;check(factory->CreateSwapChainForHwnd(queue.Get(),hwnd,&sc,nullptr,nullptr,&chain),"Swapchain");check(chain.As(&swap),"Swapchain interface");factory->MakeWindowAssociation(hwnd,DXGI_MWA_NO_ALT_ENTER);
        check(swap->SetMaximumFrameLatency(1),"Frame latency");latency=swap->GetFrameLatencyWaitableObject();
        D3D12_DESCRIPTOR_HEAP_DESC heap{};heap.Type=D3D12_DESCRIPTOR_HEAP_TYPE_RTV;heap.NumDescriptors=2;check(device->CreateDescriptorHeap(&heap,IID_PPV_ARGS(&rtvHeap)),"RTV heap");stride=device->GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_RTV);targets();
        for(auto& f:frames)check(device->CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT,IID_PPV_ARGS(&f.allocator)),"Command allocator");
        D3D12_ROOT_PARAMETER params[3]{};
        params[0].ParameterType=D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS;params[0].Constants.Num32BitValues=16;params[0].Constants.ShaderRegister=0;params[0].ShaderVisibility=D3D12_SHADER_VISIBILITY_PIXEL;
        params[1].ParameterType=D3D12_ROOT_PARAMETER_TYPE_SRV;params[1].Descriptor.ShaderRegister=0;params[1].ShaderVisibility=D3D12_SHADER_VISIBILITY_PIXEL;
        params[2].ParameterType=D3D12_ROOT_PARAMETER_TYPE_SRV;params[2].Descriptor.ShaderRegister=1;params[2].ShaderVisibility=D3D12_SHADER_VISIBILITY_PIXEL;
        D3D12_ROOT_SIGNATURE_DESC rs{};rs.NumParameters=3;rs.pParameters=params;rs.Flags=D3D12_ROOT_SIGNATURE_FLAG_ALLOW_INPUT_ASSEMBLER_INPUT_LAYOUT;
        ComPtr<ID3DBlob> serialized,error;check(D3D12SerializeRootSignature(&rs,D3D_ROOT_SIGNATURE_VERSION_1,&serialized,&error),"Root signature serialization");check(device->CreateRootSignature(0,serialized->GetBufferPointer(),serialized->GetBufferSize(),IID_PPV_ARGS(&root)),"Root signature");
        const auto module=GetModuleHandleW(nullptr);
        D3D12_HEAP_PROPERTIES memory{};memory.Type=D3D12_HEAP_TYPE_UPLOAD;
        D3D12_RESOURCE_DESC spectrumBuffer{};spectrumBuffer.Dimension=D3D12_RESOURCE_DIMENSION_BUFFER;spectrumBuffer.Width=sizeof(float)*spectrum.size();spectrumBuffer.Height=1;spectrumBuffer.DepthOrArraySize=1;spectrumBuffer.MipLevels=1;spectrumBuffer.SampleDesc.Count=1;spectrumBuffer.Layout=D3D12_TEXTURE_LAYOUT_ROW_MAJOR;
        for(auto& frame:frames){check(device->CreateCommittedResource(&memory,D3D12_HEAP_FLAG_NONE,&spectrumBuffer,D3D12_RESOURCE_STATE_GENERIC_READ,nullptr,IID_PPV_ARGS(&frame.spectrum)),"Spectrum buffer");D3D12_RANGE empty{0,0};check(frame.spectrum->Map(0,&empty,reinterpret_cast<void**>(&frame.spectrumData)),"Map spectrum");std::memset(frame.spectrumData,0,sizeof(float)*spectrum.size());}
        for(size_t i=0;i<backgroundPixels.size();++i) {
            auto resource=FindResourceW(module,MAKEINTRESOURCEW(102+static_cast<WORD>(i)),MAKEINTRESOURCEW(10));
            if(!resource)throw std::runtime_error("Missing background resource");
            const auto size=SizeofResource(module,resource);const auto pixels=static_cast<const UINT*>(LockResource(LoadResource(module,resource)));
            if(!pixels||size<8||size!=8ull+UINT64(pixels[0])*pixels[1]*4)throw std::runtime_error("Invalid background resource");
            D3D12_RESOURCE_DESC buffer{};buffer.Dimension=D3D12_RESOURCE_DIMENSION_BUFFER;buffer.Width=size;buffer.Height=1;buffer.DepthOrArraySize=1;buffer.MipLevels=1;buffer.SampleDesc.Count=1;buffer.Layout=D3D12_TEXTURE_LAYOUT_ROW_MAJOR;
            check(device->CreateCommittedResource(&memory,D3D12_HEAP_FLAG_NONE,&buffer,D3D12_RESOURCE_STATE_GENERIC_READ,nullptr,IID_PPV_ARGS(&backgroundPixels[i])),"Background buffer");
            void* mapped=nullptr;D3D12_RANGE empty{0,0};check(backgroundPixels[i]->Map(0,&empty,&mapped),"Map background buffer");
            std::memcpy(mapped,pixels,size);backgroundPixels[i]->Unmap(0,nullptr);
        }
        selectEffect(0);
        check(device->CreateCommandList(0,D3D12_COMMAND_LIST_TYPE_DIRECT,frames[0].allocator.Get(),pipeline.Get(),IID_PPV_ARGS(&commands)),"Command list");check(commands->Close(),"Close list");
        check(device->CreateFence(0,D3D12_FENCE_FLAG_NONE,IID_PPV_ARGS(&fence)),"Fence");fenceEvent=CreateEvent(nullptr,FALSE,FALSE,nullptr);if(!fenceEvent)throw std::runtime_error("CreateEvent failed");
    }
    void selectEffect(size_t index) {
        if(index>=kEffects.size()) throw std::runtime_error("Unknown effect index");
        if(!pipelines[index]) {
        auto compile=[&](const char* entry,const char* target){
            ComPtr<ID3DBlob> result,errors;
            HRESULT hr=D3DCompile(kEffects[index].source,kEffects[index].sourceSize,kEffects[index].id,nullptr,nullptr,entry,target,D3DCOMPILE_OPTIMIZATION_LEVEL3,0,&result,&errors);
            if(FAILED(hr))throw std::runtime_error(errors?static_cast<const char*>(errors->GetBufferPointer()):"HLSL compilation failed");return result;
        };
        auto vs=compile("VSMain","vs_5_1"),ps=compile("PSMain","ps_5_1");
        D3D12_GRAPHICS_PIPELINE_STATE_DESC pso{};pso.pRootSignature=root.Get();pso.VS={vs->GetBufferPointer(),vs->GetBufferSize()};pso.PS={ps->GetBufferPointer(),ps->GetBufferSize()};
        pso.RasterizerState.FillMode=D3D12_FILL_MODE_SOLID;pso.RasterizerState.CullMode=D3D12_CULL_MODE_NONE;pso.RasterizerState.DepthClipEnable=TRUE;
        auto& rt=pso.BlendState.RenderTarget[0];rt.SrcBlend=D3D12_BLEND_ONE;rt.DestBlend=D3D12_BLEND_ZERO;rt.BlendOp=D3D12_BLEND_OP_ADD;rt.SrcBlendAlpha=D3D12_BLEND_ONE;rt.DestBlendAlpha=D3D12_BLEND_ZERO;rt.BlendOpAlpha=D3D12_BLEND_OP_ADD;rt.LogicOp=D3D12_LOGIC_OP_NOOP;rt.RenderTargetWriteMask=D3D12_COLOR_WRITE_ENABLE_ALL;
        pso.DepthStencilState.DepthEnable=FALSE;pso.DepthStencilState.StencilEnable=FALSE;pso.SampleMask=UINT_MAX;pso.PrimitiveTopologyType=D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE;pso.NumRenderTargets=1;pso.RTVFormats[0]=DXGI_FORMAT_R8G8B8A8_UNORM;pso.SampleDesc.Count=1;
        check(device->CreateGraphicsPipelineState(&pso,IID_PPV_ARGS(&pipelines[index])),"Graphics pipeline");
        }
        pipeline=pipelines[index];selectedEffect=index;resetAudio();
    }
    void resize(UINT w,UINT h){
        if(!swap||!w||!h)return;
        check(queue->Signal(fence.Get(),nextFence),"Resize fence");wait(nextFence++);
        for(auto& f:frames){f.target.Reset();f.fence=0;}
        width=w;height=h;check(swap->ResizeBuffers(2,w,h,DXGI_FORMAT_R8G8B8A8_UNORM,DXGI_SWAP_CHAIN_FLAG_FRAME_LATENCY_WAITABLE_OBJECT),"Resize buffers");targets();
    }
    void draw(float time,float intensity,bool backgroundEnabled,bool audioEnabled,float sensitivity,const AudioFeatures& features,float dt) {
        UINT index=swap->GetCurrentBackBufferIndex();auto& f=frames[index];wait(f.fence);
        updateAudio(audioEnabled,sensitivity,features,dt);
        std::memcpy(f.spectrumData,spectrum.data(),sizeof(float)*spectrum.size());
        check(f.allocator->Reset(),"Reset allocator");check(commands->Reset(f.allocator.Get(),pipeline.Get()),"Reset commands");commands->SetGraphicsRootSignature(root.Get());
        float params[]={float(width),float(height),time,intensity,audioLevels[0],audioLevels[1],audioLevels[2],audioLevels[3],beat,drive,audioEnabled?1.0f:0.0f,0,backgroundEnabled?1.0f:0.0f,0,0,0};commands->SetGraphicsRoot32BitConstants(0,16,params,0);
        const size_t backgroundIndex=std::strcmp(kEffects[selectedEffect].id,"cyber")==0?1+std::min(4,int(clamp(audioEnabled?audioLevels[0]/1.35f:0,0,1)*5)):0;
        commands->SetGraphicsRootShaderResourceView(1,backgroundPixels[backgroundIndex]->GetGPUVirtualAddress());
        commands->SetGraphicsRootShaderResourceView(2,f.spectrum->GetGPUVirtualAddress());
        D3D12_VIEWPORT vp{0,0,float(width),float(height),0,1};D3D12_RECT scissor{0,0,LONG(width),LONG(height)};commands->RSSetViewports(1,&vp);commands->RSSetScissorRects(1,&scissor);
        D3D12_RESOURCE_BARRIER barrier{};barrier.Type=D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;barrier.Transition.pResource=f.target.Get();barrier.Transition.StateBefore=D3D12_RESOURCE_STATE_PRESENT;barrier.Transition.StateAfter=D3D12_RESOURCE_STATE_RENDER_TARGET;barrier.Transition.Subresource=D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
        commands->ResourceBarrier(1,&barrier);auto rtv=rtvHeap->GetCPUDescriptorHandleForHeapStart();rtv.ptr+=index*stride;commands->OMSetRenderTargets(1,&rtv,FALSE,nullptr);commands->IASetPrimitiveTopology(D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST);commands->DrawInstanced(3,1,0,0);
        std::swap(barrier.Transition.StateBefore,barrier.Transition.StateAfter);commands->ResourceBarrier(1,&barrier);check(commands->Close(),"Close commands");ID3D12CommandList* lists[]={commands.Get()};queue->ExecuteCommandLists(1,lists);
        check(swap->Present(1,0),"Present");f.fence=nextFence++;check(queue->Signal(fence.Get(),f.fence),"Submit fence");
    }
};

D3D12Renderer::D3D12Renderer(): impl(std::make_unique<Impl>()) {}
D3D12Renderer::~D3D12Renderer() = default;
HANDLE D3D12Renderer::frameReady() const { return impl->frameReady(); }
void D3D12Renderer::init(HWND hwnd, UINT w, UINT h) { impl->init(hwnd,w,h); }
void D3D12Renderer::resize(UINT w, UINT h) { impl->resize(w,h); }
void D3D12Renderer::draw(float time, float intensity, bool backgroundEnabled, bool audioEnabled, float sensitivity, const AudioFeatures& features, float delta) { impl->draw(time,intensity,backgroundEnabled,audioEnabled,sensitivity,features,delta); }
void D3D12Renderer::selectEffect(size_t index) { impl->selectEffect(index); }
