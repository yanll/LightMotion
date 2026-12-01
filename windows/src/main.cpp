#define UNICODE
#define _UNICODE
#define NOMINMAX
#include <windows.h>
#include <commctrl.h>
#include <array>
#include <chrono>
#include <stdexcept>
#include <string>
#include <algorithm>
#include "rendering/D3D12Renderer.h"
#include "effects.generated.h"
static HWND mainWindow,canvas,pauseButton,statusLabel,slider,brand,title,subtitle,hint,tech,strength,effectPicker;
static D3D12Renderer* renderer=nullptr;
static bool paused=false,active=true,dirty=true;
static float intensity=1.0f,elapsed=0;
static size_t selectedEffect=0;
static HBRUSH background=CreateSolidBrush(RGB(5,8,15));
static std::array<HFONT,4> fonts{};
static UINT dpi=96;
static int px(int v){return MulDiv(v,dpi,96);}
static void updateLabels(){
    SetWindowTextW(pauseButton,paused?L"继续播放":L"暂停播放");
    std::wstring text=paused?L"○  光停在这一刻":std::wstring(L"●  ")+kEffects[selectedEffect].name+L" · 播放中";
    SetWindowTextW(statusLabel,text.c_str());SetWindowTextW(subtitle,kEffects[selectedEffect].description);
}
static void toggle(){paused=!paused;dirty=true;updateLabels();}
static void selectEffect(size_t index){
    try { if(renderer)renderer->selectEffect(index);selectedEffect=index;elapsed=0;dirty=true;updateLabels(); }
    catch(const std::exception& error){SendMessageW(effectPicker,CB_SETCURSEL,selectedEffect,0);MessageBoxA(mainWindow,error.what(),"Effect error",MB_ICONERROR);}
}
static void layout(){
    RECT rect;GetClientRect(mainWindow,&rect);int w=rect.right,h=rect.bottom;
    MoveWindow(effectPicker,w/2-px(105),px(14),px(210),px(220),TRUE);
    MoveWindow(brand,0,px(54),w,px(18),TRUE);MoveWindow(title,0,px(85),w,px(57),TRUE);MoveWindow(subtitle,0,px(149),w,px(24),TRUE);
    MoveWindow(canvas,0,px(184),w,std::max(px(100),h-px(365)),TRUE);
    MoveWindow(statusLabel,0,h-px(177),w,px(22),TRUE);MoveWindow(hint,0,h-px(145),w,px(20),TRUE);
    MoveWindow(pauseButton,w/2-px(150),h-px(103),px(126),px(38),TRUE);MoveWindow(strength,w/2+px(1),h-px(96),px(38),px(25),TRUE);MoveWindow(slider,w/2+px(42),h-px(101),px(115),px(35),TRUE);MoveWindow(tech,0,h-px(35),w,px(18),TRUE);
    if(renderer){RECT r;GetClientRect(canvas,&r);renderer->resize(r.right,r.bottom);}dirty=true;
}
static LRESULT CALLBACK canvasProc(HWND hwnd,UINT msg,WPARAM w,LPARAM l){
    if(msg==WM_LBUTTONUP){toggle();return 0;}
    if(msg==WM_ERASEBKGND)return 1;
    if(msg==WM_PAINT){PAINTSTRUCT ps;BeginPaint(hwnd,&ps);EndPaint(hwnd,&ps);dirty=true;return 0;}
    return DefWindowProcW(hwnd,msg,w,l);
}
static LRESULT CALLBACK windowProc(HWND hwnd,UINT msg,WPARAM w,LPARAM l){
    switch(msg){
    case WM_SIZE:if(canvas)layout();return 0;
    case WM_DPICHANGED:dpi=HIWORD(w);{auto r=reinterpret_cast<RECT*>(l);SetWindowPos(hwnd,nullptr,r->left,r->top,r->right-r->left,r->bottom-r->top,SWP_NOZORDER|SWP_NOACTIVATE);}return 0;
    case WM_GETMINMAXINFO:{auto info=reinterpret_cast<MINMAXINFO*>(l);info->ptMinTrackSize={px(640),px(680)};return 0;}
    case WM_ACTIVATE:active=LOWORD(w)!=WA_INACTIVE;dirty=true;return 0;
    case WM_COMMAND:if(LOWORD(w)==1)toggle();else if(LOWORD(w)==2&&HIWORD(w)==CBN_SELCHANGE)selectEffect(static_cast<size_t>(SendMessageW(effectPicker,CB_GETCURSEL,0,0)));return 0;
    case WM_HSCROLL:if(reinterpret_cast<HWND>(l)==slider){intensity=0.3f+float(SendMessageW(slider,TBM_GETPOS,0,0))/100;dirty=true;}return 0;
    case WM_KEYDOWN:if(w==VK_SPACE){toggle();return 0;}break;
    case WM_CTLCOLORSTATIC:{auto dc=reinterpret_cast<HDC>(w);SetBkColor(dc,RGB(5,8,15));SetTextColor(dc,reinterpret_cast<HWND>(l)==statusLabel?RGB(120,209,209):reinterpret_cast<HWND>(l)==title?RGB(242,243,248):RGB(132,140,157));return reinterpret_cast<LRESULT>(background);}
    case WM_DESTROY:PostQuitMessage(0);return 0;
    }return DefWindowProcW(hwnd,msg,w,l);
}
int WINAPI wWinMain(HINSTANCE instance,HINSTANCE,PWSTR,int show){
    try{
        SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        INITCOMMONCONTROLSEX controls{sizeof(controls),ICC_BAR_CLASSES};InitCommonControlsEx(&controls);
        WNDCLASSW wc{};wc.lpfnWndProc=windowProc;wc.hInstance=instance;wc.lpszClassName=L"LumaWindow";wc.hCursor=LoadCursor(nullptr,IDC_ARROW);wc.hbrBackground=background;RegisterClassW(&wc);
        wc.lpfnWndProc=canvasProc;wc.lpszClassName=L"LumaCanvas";RegisterClassW(&wc);
        mainWindow=CreateWindowExW(0,L"LumaWindow",L"光影动效",WS_OVERLAPPEDWINDOW|WS_CLIPCHILDREN,CW_USEDEFAULT,CW_USEDEFAULT,1100,900,nullptr,nullptr,instance,nullptr);
        if(!mainWindow)throw std::runtime_error("Create window failed");dpi=GetDpiForWindow(mainWindow);
        fonts[0]=CreateFontW(-px(11),0,0,0,FW_NORMAL,FALSE,FALSE,FALSE,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Microsoft YaHei UI");
        fonts[1]=CreateFontW(-px(38),0,0,0,FW_LIGHT,FALSE,FALSE,FALSE,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Microsoft YaHei UI");
        fonts[2]=CreateFontW(-px(13),0,0,0,FW_NORMAL,FALSE,FALSE,FALSE,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Microsoft YaHei UI");
        fonts[3]=CreateFontW(-px(9),0,0,0,FW_NORMAL,FALSE,FALSE,FALSE,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Segoe UI");
        auto label=[&](const wchar_t* text,int font){HWND h=CreateWindowW(L"STATIC",text,WS_CHILD|WS_VISIBLE|SS_CENTER,0,0,1,1,mainWindow,nullptr,instance,nullptr);SendMessageW(h,WM_SETFONT,reinterpret_cast<WPARAM>(fonts[font]),TRUE);return h;};
        brand=label(L"L U M A   /   光 影 动 效",0);title=label(L"让光，慢下来。",1);subtitle=label(L"一呼一吸之间，感受光的流动",2);statusLabel=label(L"●  呼吸进行中",2);hint=label(L"轻触画面，暂停这一刻",0);tech=label(L"D I R E C T 3 D  1 2   ·   R E A L T I M E   L I G H T",3);strength=label(L"光强",0);
        pauseButton=CreateWindowW(L"BUTTON",L"暂停呼吸",WS_CHILD|WS_VISIBLE|WS_TABSTOP|BS_PUSHBUTTON,0,0,1,1,mainWindow,reinterpret_cast<HMENU>(1),instance,nullptr);SendMessageW(pauseButton,WM_SETFONT,reinterpret_cast<WPARAM>(fonts[2]),TRUE);
        slider=CreateWindowW(TRACKBAR_CLASSW,L"光强",WS_CHILD|WS_VISIBLE|WS_TABSTOP|TBS_NOTICKS,0,0,1,1,mainWindow,nullptr,instance,nullptr);SendMessageW(slider,TBM_SETRANGE,TRUE,MAKELONG(0,150));SendMessageW(slider,TBM_SETPOS,TRUE,70);
        effectPicker=CreateWindowW(L"COMBOBOX",L"光影特效",WS_CHILD|WS_VISIBLE|WS_TABSTOP|CBS_DROPDOWNLIST|WS_VSCROLL,0,0,1,1,mainWindow,reinterpret_cast<HMENU>(2),instance,nullptr);
        SendMessageW(effectPicker,WM_SETFONT,reinterpret_cast<WPARAM>(fonts[2]),TRUE);
        for(const auto& effect:kEffects)SendMessageW(effectPicker,CB_ADDSTRING,0,reinterpret_cast<LPARAM>(effect.name));
        SendMessageW(effectPicker,CB_SETCURSEL,0,0);
        updateLabels();
        canvas=CreateWindowW(L"LumaCanvas",L"光影画面",WS_CHILD|WS_VISIBLE,0,0,1,1,mainWindow,nullptr,instance,nullptr);layout();
        D3D12Renderer gpu;RECT r;GetClientRect(canvas,&r);gpu.init(canvas,r.right,r.bottom);renderer=&gpu;
        ShowWindow(mainWindow,show);UpdateWindow(mainWindow);
        auto previous=std::chrono::steady_clock::now();bool running=true;
        while(running){
            MSG message;while(PeekMessageW(&message,nullptr,0,0,PM_REMOVE)){if(message.message==WM_QUIT){running=false;break;}TranslateMessage(&message);DispatchMessageW(&message);}
            if(!running)break;
            auto now=std::chrono::steady_clock::now();float dt=std::chrono::duration<float>(now-previous).count();previous=now;
            if(active&&!IsIconic(mainWindow)&&(!paused||dirty)){
                if(!paused)elapsed+=std::min(dt,0.1f);
                if(!paused){HANDLE ready=gpu.frameReady();if(MsgWaitForMultipleObjectsEx(1,&ready,100,QS_ALLINPUT,MWMO_INPUTAVAILABLE)==WAIT_OBJECT_0+1)continue;}
                gpu.draw(elapsed,intensity);dirty=false;
            }else{MsgWaitForMultipleObjectsEx(0,nullptr,INFINITE,QS_ALLINPUT,MWMO_INPUTAVAILABLE);previous=std::chrono::steady_clock::now();}
        }
        renderer=nullptr;
        for(auto f:fonts)DeleteObject(f);DeleteObject(background);return 0;
    }catch(const std::exception& e){renderer=nullptr;MessageBoxA(nullptr,e.what(),"Luma renderer error",MB_ICONERROR);return 1;}
}
