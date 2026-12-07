#define UNICODE
#define _UNICODE
#define NOMINMAX
#include <windows.h>
#include <commctrl.h>
#include <array>
#include <chrono>
#include <stdexcept>
#include <algorithm>
#include <string>
#include "rendering/D3D12Renderer.h"
#include "effects.generated.h"

static HWND mainWindow,canvas,settingsButton,settingsPanel,audioButton,audioTooltip,slider,effectPicker;
static D3D12Renderer* renderer=nullptr;
static bool active=true,dirty=true;
static bool settingsVisible=false;
static float intensity=1.0f,elapsed=0;
static size_t selectedEffect=0;
static HBRUSH background=CreateSolidBrush(RGB(0,0,0));
static HBRUSH panelBackground=CreateSolidBrush(RGB(14,17,24));
static std::array<HFONT,2> fonts{};
static UINT dpi=96;
static int px(int v){return MulDiv(v,dpi,96);}

static void selectEffect(size_t index){
    try { if(renderer)renderer->selectEffect(index);selectedEffect=index;elapsed=0;dirty=true; }
    catch(const std::exception& error){if(effectPicker)SendMessageW(effectPicker,CB_SETCURSEL,selectedEffect,0);MessageBoxA(mainWindow,error.what(),"Effect error",MB_ICONERROR);}
}
static void layout(){
    RECT rect;GetClientRect(mainWindow,&rect);int w=rect.right,h=rect.bottom;
    if(canvas)MoveWindow(canvas,0,0,w,h,TRUE);
    if(settingsButton)MoveWindow(settingsButton,px(16),h-px(58),px(42),px(42),TRUE);
    if(audioButton)MoveWindow(audioButton,(w-px(42))/2,h-px(58),px(42),px(42),TRUE);
    if(audioTooltip){
        TOOLINFOW info{};info.cbSize=sizeof(info);info.hwnd=mainWindow;info.uId=5;
        info.rect={(w-px(42))/2,h-px(58),(w+px(42))/2,h-px(16)};
        SendMessageW(audioTooltip,TTM_NEWTOOLRECTW,0,reinterpret_cast<LPARAM>(&info));
    }
    if(settingsPanel){
        MoveWindow(settingsPanel,px(16),std::max(px(16),h-px(298)),px(310),px(230),TRUE);
        MoveWindow(effectPicker,px(16),px(52),px(278),px(200),TRUE);
        MoveWindow(slider,px(16),px(126),px(278),px(34),TRUE);
    }
    if(renderer){RECT r;GetClientRect(canvas,&r);renderer->resize(r.right,r.bottom);}dirty=true;
}
static LRESULT CALLBACK canvasProc(HWND hwnd,UINT msg,WPARAM w,LPARAM l){
    if(msg==WM_ERASEBKGND)return 1;
    if(msg==WM_PAINT){PAINTSTRUCT ps;BeginPaint(hwnd,&ps);EndPaint(hwnd,&ps);dirty=true;return 0;}
    return DefWindowProcW(hwnd,msg,w,l);
}
static LRESULT CALLBACK settingsProc(HWND hwnd,UINT msg,WPARAM w,LPARAM l){
    switch(msg){
    case WM_COMMAND:
        if(LOWORD(w)==2&&HIWORD(w)==CBN_SELCHANGE)selectEffect(static_cast<size_t>(SendMessageW(effectPicker,CB_GETCURSEL,0,0)));
        return 0;
    case WM_HSCROLL:
        if(reinterpret_cast<HWND>(l)==slider){intensity=0.3f+float(SendMessageW(slider,TBM_GETPOS,0,0))/100;dirty=true;}
        return 0;
    case WM_CTLCOLORSTATIC:{auto dc=reinterpret_cast<HDC>(w);SetBkColor(dc,RGB(14,17,24));SetTextColor(dc,RGB(235,238,245));return reinterpret_cast<LRESULT>(panelBackground);}
    case WM_ERASEBKGND:return 1;
    }
    return DefWindowProcW(hwnd,msg,w,l);
}
static LRESULT CALLBACK windowProc(HWND hwnd,UINT msg,WPARAM w,LPARAM l){
    switch(msg){
    case WM_SIZE:if(canvas)layout();return 0;
    case WM_DPICHANGED:dpi=HIWORD(w);{auto r=reinterpret_cast<RECT*>(l);SetWindowPos(hwnd,nullptr,r->left,r->top,r->right-r->left,r->bottom-r->top,SWP_NOZORDER|SWP_NOACTIVATE);}return 0;
    case WM_GETMINMAXINFO:{auto info=reinterpret_cast<MINMAXINFO*>(l);info->ptMinTrackSize={px(640),px(480)};return 0;}
    case WM_ACTIVATE:active=LOWORD(w)!=WA_INACTIVE;dirty=true;return 0;
    case WM_COMMAND:
        if(LOWORD(w)==4&&HIWORD(w)==BN_CLICKED){settingsVisible=!settingsVisible;ShowWindow(settingsPanel,settingsVisible?SW_SHOW:SW_HIDE);return 0;}
        return 0;
    case WM_DRAWITEM:{
        auto item=reinterpret_cast<DRAWITEMSTRUCT*>(l);
        if(item->hwndItem==settingsButton){FillRect(item->hDC,&item->rcItem,background);SetBkMode(item->hDC,TRANSPARENT);SetTextColor(item->hDC,RGB(245,247,250));SelectObject(item->hDC,fonts[1]);DrawTextW(item->hDC,L"⚙",-1,&item->rcItem,DT_CENTER|DT_VCENTER|DT_SINGLELINE);return TRUE;}
        if(item->hwndItem==audioButton){
            FillRect(item->hDC,&item->rcItem,background);
            auto pen=CreatePen(PS_SOLID,px(2),RGB(100,100,100));auto old=SelectObject(item->hDC,pen);
            int cx=(item->rcItem.left+item->rcItem.right)/2,cy=(item->rcItem.top+item->rcItem.bottom)/2;
            const int heights[]={4,12,18,10,4};
            for(int i=0;i<5;++i){int x=cx+px((i-2)*4),half=px(heights[i])/2;MoveToEx(item->hDC,x,cy-half,nullptr);LineTo(item->hDC,x,cy+half);}
            SelectObject(item->hDC,old);DeleteObject(pen);return TRUE;
        }
        break;
    }
    case WM_CTLCOLORSTATIC:{auto dc=reinterpret_cast<HDC>(w);SetBkColor(dc,RGB(0,0,0));SetTextColor(dc,RGB(235,238,245));return reinterpret_cast<LRESULT>(background);}
    case WM_DESTROY:PostQuitMessage(0);return 0;
    }
    return DefWindowProcW(hwnd,msg,w,l);
}

int WINAPI wWinMain(HINSTANCE instance,HINSTANCE,PWSTR,int show){
    try{
        SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        INITCOMMONCONTROLSEX controls{sizeof(controls),ICC_BAR_CLASSES};InitCommonControlsEx(&controls);
        WNDCLASSW wc{};wc.lpfnWndProc=windowProc;wc.hInstance=instance;wc.hIcon=LoadIconW(instance,MAKEINTRESOURCEW(101));wc.lpszClassName=L"LumaWindow";wc.hCursor=LoadCursor(nullptr,IDC_ARROW);wc.hbrBackground=background;RegisterClassW(&wc);
        wc.lpfnWndProc=canvasProc;wc.lpszClassName=L"LumaCanvas";RegisterClassW(&wc);
        wc.lpfnWndProc=settingsProc;wc.lpszClassName=L"LumaSettings";wc.hbrBackground=panelBackground;RegisterClassW(&wc);
        mainWindow=CreateWindowExW(0,L"LumaWindow",L"光影动效",WS_OVERLAPPEDWINDOW|WS_CLIPCHILDREN,CW_USEDEFAULT,CW_USEDEFAULT,1100,900,nullptr,nullptr,instance,nullptr);
        if(!mainWindow)throw std::runtime_error("Create window failed");dpi=GetDpiForWindow(mainWindow);
        fonts[0]=CreateFontW(-px(12),0,0,0,FW_NORMAL,FALSE,FALSE,FALSE,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Microsoft YaHei UI");
        fonts[1]=CreateFontW(-px(24),0,0,0,FW_NORMAL,FALSE,FALSE,FALSE,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Segoe UI Symbol");
        canvas=CreateWindowW(L"LumaCanvas",L"光影画面",WS_CHILD|WS_VISIBLE,0,0,1,1,mainWindow,nullptr,instance,nullptr);
        settingsButton=CreateWindowW(L"BUTTON",L"",WS_CHILD|WS_VISIBLE|WS_TABSTOP|BS_OWNERDRAW,0,0,1,1,mainWindow,reinterpret_cast<HMENU>(4),instance,nullptr);
        // Windows has no capture backend yet; keep the shared music control visibly unavailable.
        audioButton=CreateWindowW(L"BUTTON",L"音乐律动（Windows 尚未接入音频采集）",WS_CHILD|WS_VISIBLE|WS_DISABLED|BS_OWNERDRAW,0,0,1,1,mainWindow,reinterpret_cast<HMENU>(5),instance,nullptr);
        audioTooltip=CreateWindowExW(WS_EX_TOPMOST,TOOLTIPS_CLASSW,nullptr,WS_POPUP|TTS_ALWAYSTIP,0,0,0,0,mainWindow,nullptr,instance,nullptr);
        TOOLINFOW musicTip{};musicTip.cbSize=sizeof(musicTip);musicTip.uFlags=TTF_SUBCLASS;musicTip.hwnd=mainWindow;musicTip.uId=5;
        musicTip.lpszText=const_cast<wchar_t*>(L"音乐律动：Windows 尚未接入音频采集");
        SendMessageW(audioTooltip,TTM_ADDTOOLW,0,reinterpret_cast<LPARAM>(&musicTip));
        settingsPanel=CreateWindowExW(WS_EX_LAYERED,L"LumaSettings",L"设置",WS_CHILD|WS_CLIPCHILDREN,0,0,1,1,mainWindow,nullptr,instance,nullptr);
        SetLayeredWindowAttributes(settingsPanel,0,128,LWA_ALPHA);
        auto heading=CreateWindowW(L"STATIC",L"设置",WS_CHILD|WS_VISIBLE|SS_LEFT,px(16),px(16),px(278),px(26),settingsPanel,nullptr,instance,nullptr);
        SendMessageW(heading,WM_SETFONT,reinterpret_cast<WPARAM>(fonts[0]),TRUE);
        effectPicker=CreateWindowW(L"COMBOBOX",L"",WS_CHILD|WS_VISIBLE|WS_TABSTOP|CBS_DROPDOWNLIST|WS_VSCROLL,0,0,1,1,settingsPanel,reinterpret_cast<HMENU>(2),instance,nullptr);
        SendMessageW(effectPicker,WM_SETFONT,reinterpret_cast<WPARAM>(fonts[0]),TRUE);
        for(const auto& effect:kEffects)SendMessageW(effectPicker,CB_ADDSTRING,0,reinterpret_cast<LPARAM>(effect.name));
        SendMessageW(effectPicker,CB_SETCURSEL,0,0);
        auto strength=CreateWindowW(L"STATIC",L"光强",WS_CHILD|WS_VISIBLE|SS_LEFT,px(16),px(104),px(278),px(20),settingsPanel,nullptr,instance,nullptr);
        SendMessageW(strength,WM_SETFONT,reinterpret_cast<WPARAM>(fonts[0]),TRUE);
        slider=CreateWindowW(TRACKBAR_CLASSW,L"光强",WS_CHILD|WS_VISIBLE|WS_TABSTOP|TBS_NOTICKS,0,0,1,1,settingsPanel,nullptr,instance,nullptr);
        SendMessageW(slider,TBM_SETRANGE,TRUE,MAKELONG(0,150));SendMessageW(slider,TBM_SETPOS,TRUE,70);
        auto audioStatus=CreateWindowW(L"STATIC",L"音乐律动：Windows 尚未接入音频采集",WS_CHILD|WS_VISIBLE|SS_LEFT,px(16),px(178),px(278),px(36),settingsPanel,nullptr,instance,nullptr);
        SendMessageW(audioStatus,WM_SETFONT,reinterpret_cast<WPARAM>(fonts[0]),TRUE);
        ShowWindow(settingsPanel,SW_HIDE);
        layout();
        D3D12Renderer gpu;RECT r;GetClientRect(canvas,&r);gpu.init(canvas,r.right,r.bottom);renderer=&gpu;
        ShowWindow(mainWindow,show);UpdateWindow(mainWindow);
        auto previous=std::chrono::steady_clock::now();bool running=true;
        while(running){
            MSG message;while(PeekMessageW(&message,nullptr,0,0,PM_REMOVE)){if(message.message==WM_QUIT){running=false;break;}TranslateMessage(&message);DispatchMessageW(&message);}
            if(!running)break;
            auto now=std::chrono::steady_clock::now();float dt=std::chrono::duration<float>(now-previous).count();previous=now;
            if(active&&!IsIconic(mainWindow)){
                elapsed+=std::min(dt,0.1f);
                {HANDLE ready=gpu.frameReady();if(MsgWaitForMultipleObjectsEx(1,&ready,100,QS_ALLINPUT,MWMO_INPUTAVAILABLE)==WAIT_OBJECT_0+1)continue;}
                gpu.draw(elapsed,intensity);dirty=false;
            }else{MsgWaitForMultipleObjectsEx(0,nullptr,INFINITE,QS_ALLINPUT,MWMO_INPUTAVAILABLE);previous=std::chrono::steady_clock::now();}
        }
        renderer=nullptr;
        for(auto f:fonts)DeleteObject(f);DeleteObject(background);DeleteObject(panelBackground);return 0;
    }catch(const std::exception& e){renderer=nullptr;MessageBoxA(nullptr,e.what(),"Luma renderer error",MB_ICONERROR);return 1;}
}
