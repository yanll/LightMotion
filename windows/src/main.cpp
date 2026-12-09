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
#include <cwchar>
#include <cstring>
#include "rendering/D3D12Renderer.h"
#include "effects.generated.h"

static HWND mainWindow,canvas,settingsButton,settingsPanel,audioButton,backgroundCheckbox,slider,sensitivitySlider,effectPicker,intensityValue,sensitivityValue;
static D3D12Renderer* renderer=nullptr;
static LoopbackCapture audioCapture;
static bool dirty=true;
static bool settingsVisible=false,backgroundEnabled=true,audioEnabled=false;
static float intensity=1.0f,elapsed=0;
static size_t selectedEffect=0;
static HBRUSH background=CreateSolidBrush(RGB(0,0,0));
static HBRUSH panelBackground=CreateSolidBrush(RGB(14,17,24));
static std::array<HFONT,2> fonts{};
static UINT dpi=96;
static ULONGLONG settingsOutsideSince=0;
static constexpr UINT_PTR settingsTimer=7;
static constexpr UINT_PTR resizeTimer=8;
static auto previousFrame=std::chrono::steady_clock::now();
static int px(int v){return MulDiv(v,dpi,96);}

static void hideSettings(){
    settingsVisible=false;ShowWindow(settingsPanel,SW_HIDE);KillTimer(mainWindow,settingsTimer);settingsOutsideSince=0;
    if(IsChild(settingsPanel,GetFocus()))SetFocus(canvas);
}
static void updateValues(){
    wchar_t text[24];
    swprintf(text,24,L"%.2f",intensity);SetWindowTextW(intensityValue,text);
    swprintf(text,24,L"%.2f",0.5f+float(SendMessageW(sensitivitySlider,TBM_GETPOS,0,0))/100);SetWindowTextW(sensitivityValue,text);
}
static void drawAudioButton(const DRAWITEMSTRUCT* item){
    FillRect(item->hDC,&item->rcItem,panelBackground);
    int cx=(item->rcItem.left+item->rcItem.right)/2,cy=(item->rcItem.top+item->rcItem.bottom)/2;
    HBRUSH brush=CreateSolidBrush(audioCapture.failed()?RGB(230,104,83):audioEnabled?RGB(77,223,188):RGB(235,238,245));auto oldBrush=SelectObject(item->hDC,brush);auto oldPen=SelectObject(item->hDC,GetStockObject(NULL_PEN));
    if(audioEnabled){RECT a{cx-px(11),cy-px(15),cx-px(3),cy+px(15)},b{cx+px(3),cy-px(15),cx+px(11),cy+px(15)};FillRect(item->hDC,&a,brush);FillRect(item->hDC,&b,brush);}
    else{POINT points[]={{cx-px(10),cy-px(16)},{cx+px(16),cy},{cx-px(10),cy+px(16)}};Polygon(item->hDC,points,3);}
    SelectObject(item->hDC,oldPen);SelectObject(item->hDC,oldBrush);DeleteObject(brush);
}

static void selectEffect(size_t index){
    try { if(renderer)renderer->selectEffect(index);selectedEffect=index;elapsed=0;dirty=true;
        if(std::strcmp(kEffects[index].id,"cyber")==0)backgroundEnabled=true;
        SendMessageW(backgroundCheckbox,BM_SETCHECK,backgroundEnabled?BST_CHECKED:BST_UNCHECKED,0);
    }
    catch(const std::exception& error){if(effectPicker)SendMessageW(effectPicker,CB_SETCURSEL,selectedEffect,0);MessageBoxA(mainWindow,error.what(),"Effect error",MB_ICONERROR);}
}
static void positionOverlays(){
    RECT rect;GetClientRect(mainWindow,&rect);int w=rect.right,h=rect.bottom;
    POINT origin{0,0};ClientToScreen(mainWindow,&origin);
    if(settingsButton)MoveWindow(settingsButton,origin.x+px(16),origin.y+h-px(58),px(42),px(42),TRUE);
    if(settingsPanel)MoveWindow(settingsPanel,origin.x+px(16),origin.y+std::max(px(16),h-px(354)),px(310),px(286),TRUE);
}
static void layout(){
    RECT rect;GetClientRect(mainWindow,&rect);int w=rect.right,h=rect.bottom;
    if(canvas)MoveWindow(canvas,0,0,w,h,TRUE);
    positionOverlays();
    if(settingsPanel){
        MoveWindow(effectPicker,px(16),px(16),px(278),px(200),TRUE);
        MoveWindow(backgroundCheckbox,px(16),px(244),px(278),px(30),TRUE);
        MoveWindow(slider,px(16),px(80),px(278),px(34),TRUE);
        MoveWindow(sensitivitySlider,px(16),px(140),px(278),px(34),TRUE);
        MoveWindow(audioButton,px(127),px(180),px(56),px(56),TRUE);
        MoveWindow(intensityValue,px(232),px(60),px(62),px(20),TRUE);
        MoveWindow(sensitivityValue,px(232),px(120),px(62),px(20),TRUE);
    }
    if(renderer){RECT r;GetClientRect(canvas,&r);renderer->resize(r.right,r.bottom);}dirty=true;
}
static void drawFrame(){
    const auto now=std::chrono::steady_clock::now();
    const float dt=std::chrono::duration<float>(now-previousFrame).count();previousFrame=now;
    if(!renderer||IsIconic(mainWindow))return;
    elapsed+=std::min(dt,0.1f);
    const float sensitivity=0.5f+float(SendMessageW(sensitivitySlider,TBM_GETPOS,0,0))/100;
    renderer->draw(elapsed,intensity,backgroundEnabled,audioEnabled,sensitivity,audioCapture.latest(),dt);dirty=false;
}
static LRESULT CALLBACK settingsButtonProc(HWND hwnd,UINT msg,WPARAM w,LPARAM l){
    switch(msg){
    case WM_MOUSEACTIVATE:return MA_NOACTIVATE;
    case WM_LBUTTONUP:SendMessageW(mainWindow,WM_COMMAND,MAKEWPARAM(4,BN_CLICKED),reinterpret_cast<LPARAM>(hwnd));return 0;
    case WM_PAINT:{
        PAINTSTRUCT ps;auto dc=BeginPaint(hwnd,&ps);RECT rect;GetClientRect(hwnd,&rect);
        FillRect(dc,&rect,background);int cx=(rect.left+rect.right)/2,cy=(rect.top+rect.bottom)/2;
        auto oldBrush=SelectObject(dc,GetStockObject(WHITE_BRUSH));auto oldPen=SelectObject(dc,GetStockObject(NULL_PEN));
        for(int i=-1;i<=1;++i)Ellipse(dc,cx+px(i*9)-px(2),cy-px(2),cx+px(i*9)+px(2),cy+px(2));
        SelectObject(dc,oldPen);SelectObject(dc,oldBrush);EndPaint(hwnd,&ps);return 0;
    }
    case WM_ERASEBKGND:return 1;
    }
    return DefWindowProcW(hwnd,msg,w,l);
}
static LRESULT CALLBACK canvasProc(HWND hwnd,UINT msg,WPARAM w,LPARAM l){
    if(msg==WM_ERASEBKGND)return 1;
    if(msg==WM_PAINT){PAINTSTRUCT ps;BeginPaint(hwnd,&ps);EndPaint(hwnd,&ps);dirty=true;return 0;}
    return DefWindowProcW(hwnd,msg,w,l);
}
static LRESULT CALLBACK settingsProc(HWND hwnd,UINT msg,WPARAM w,LPARAM l){
    switch(msg){
    case WM_COMMAND:
        if(LOWORD(w)==6&&HIWORD(w)==BN_CLICKED){backgroundEnabled=SendMessageW(backgroundCheckbox,BM_GETCHECK,0,0)==BST_CHECKED;dirty=true;}
        else if(LOWORD(w)==2&&HIWORD(w)==CBN_SELCHANGE)selectEffect(static_cast<size_t>(SendMessageW(effectPicker,CB_GETCURSEL,0,0)));
        else if(LOWORD(w)==5&&HIWORD(w)==BN_CLICKED){audioEnabled=!audioEnabled;if(audioEnabled)audioCapture.start();else audioCapture.stop();InvalidateRect(audioButton,nullptr,FALSE);dirty=true;}
        return 0;
    case WM_HSCROLL:
        if(reinterpret_cast<HWND>(l)==slider){intensity=0.3f+float(SendMessageW(slider,TBM_GETPOS,0,0))/100;dirty=true;}
        updateValues();
        return 0;
    case WM_DRAWITEM:{auto item=reinterpret_cast<DRAWITEMSTRUCT*>(l);if(item->hwndItem==audioButton){drawAudioButton(item);return TRUE;}break;}
    case WM_CTLCOLORSTATIC:{auto dc=reinterpret_cast<HDC>(w);SetBkColor(dc,RGB(14,17,24));SetTextColor(dc,RGB(235,238,245));return reinterpret_cast<LRESULT>(panelBackground);}
    case WM_ERASEBKGND:return 1;
    case WM_PAINT:{PAINTSTRUCT ps;auto dc=BeginPaint(hwnd,&ps);RECT rect;GetClientRect(hwnd,&rect);FillRect(dc,&rect,panelBackground);EndPaint(hwnd,&ps);return 0;}
    }
    return DefWindowProcW(hwnd,msg,w,l);
}
static LRESULT CALLBACK windowProc(HWND hwnd,UINT msg,WPARAM w,LPARAM l){
    switch(msg){
    case WM_SIZE:if(canvas){layout();drawFrame();}return 0;
    case WM_ENTERSIZEMOVE:SetTimer(hwnd,resizeTimer,16,nullptr);return 0;
    case WM_EXITSIZEMOVE:KillTimer(hwnd,resizeTimer);if(canvas)layout();return 0;
    case WM_MOVE:if(settingsButton)positionOverlays();return 0;
    case WM_DPICHANGED:dpi=HIWORD(w);{auto r=reinterpret_cast<RECT*>(l);SetWindowPos(hwnd,nullptr,r->left,r->top,r->right-r->left,r->bottom-r->top,SWP_NOZORDER|SWP_NOACTIVATE);}return 0;
    case WM_GETMINMAXINFO:{auto info=reinterpret_cast<MINMAXINFO*>(l);info->ptMinTrackSize={px(640),px(480)};return 0;}
    case WM_COMMAND:
        if(LOWORD(w)==4&&HIWORD(w)==BN_CLICKED){
            if(settingsVisible)hideSettings();else{settingsVisible=true;settingsOutsideSince=GetTickCount64();ShowWindow(settingsPanel,SW_SHOW);SetTimer(hwnd,settingsTimer,100,nullptr);}return 0;
        }
        return 0;
    case WM_TIMER:
        if(w==resizeTimer){drawFrame();return 0;}
        if(w==settingsTimer&&settingsVisible){
            POINT pointer;GetCursorPos(&pointer);RECT rect;GetWindowRect(settingsPanel,&rect);
            HWND captured=GetCapture();
            bool interacting=PtInRect(&rect,pointer)||IsChild(settingsPanel,GetFocus())||SendMessageW(effectPicker,CB_GETDROPPEDSTATE,0,0)||(captured&&(captured==settingsPanel||IsChild(settingsPanel,captured)));
            if(interacting)settingsOutsideSince=0;
            else if(!settingsOutsideSince)settingsOutsideSince=GetTickCount64();
            else if(GetTickCount64()-settingsOutsideSince>=2000)hideSettings();
            return 0;
        }break;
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
        wc.lpfnWndProc=settingsButtonProc;wc.lpszClassName=L"LumaSettingsButton";wc.hbrBackground=background;RegisterClassW(&wc);
        wc.lpfnWndProc=settingsProc;wc.lpszClassName=L"LumaSettings";wc.hbrBackground=panelBackground;RegisterClassW(&wc);
        mainWindow=CreateWindowExW(0,L"LumaWindow",L"光影动效",WS_OVERLAPPEDWINDOW|WS_CLIPCHILDREN,CW_USEDEFAULT,CW_USEDEFAULT,1100,900,nullptr,nullptr,instance,nullptr);
        if(!mainWindow)throw std::runtime_error("Create window failed");dpi=GetDpiForWindow(mainWindow);
        fonts[0]=CreateFontW(-px(12),0,0,0,FW_NORMAL,FALSE,FALSE,FALSE,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Microsoft YaHei UI");
        fonts[1]=CreateFontW(-px(24),0,0,0,FW_NORMAL,FALSE,FALSE,FALSE,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Segoe UI Symbol");
        canvas=CreateWindowW(L"LumaCanvas",L"光影画面",WS_CHILD|WS_VISIBLE|WS_CLIPSIBLINGS,0,0,1,1,mainWindow,nullptr,instance,nullptr);
        // Owned popups remain above the D3D swapchain's child window.
        settingsButton=CreateWindowExW(WS_EX_TOOLWINDOW|WS_EX_NOACTIVATE,L"LumaSettingsButton",L"设置",WS_POPUP|WS_VISIBLE,0,0,1,1,mainWindow,nullptr,instance,nullptr);
        settingsPanel=CreateWindowExW(WS_EX_TOOLWINDOW|WS_EX_LAYERED,L"LumaSettings",L"设置",WS_POPUP|WS_CLIPCHILDREN,0,0,1,1,mainWindow,nullptr,instance,nullptr);
        SetLayeredWindowAttributes(settingsPanel,0,230,LWA_ALPHA);
        effectPicker=CreateWindowW(L"COMBOBOX",L"",WS_CHILD|WS_VISIBLE|WS_TABSTOP|CBS_DROPDOWNLIST|WS_VSCROLL,0,0,1,1,settingsPanel,reinterpret_cast<HMENU>(2),instance,nullptr);
        SendMessageW(effectPicker,WM_SETFONT,reinterpret_cast<WPARAM>(fonts[0]),TRUE);
        for(const auto& effect:kEffects)SendMessageW(effectPicker,CB_ADDSTRING,0,reinterpret_cast<LPARAM>(effect.name));
        SendMessageW(effectPicker,CB_SETCURSEL,0,0);
        backgroundCheckbox=CreateWindowW(L"BUTTON",L"显示背景",WS_CHILD|WS_VISIBLE|WS_TABSTOP|BS_AUTOCHECKBOX,0,0,1,1,settingsPanel,reinterpret_cast<HMENU>(6),instance,nullptr);
        SendMessageW(backgroundCheckbox,WM_SETFONT,reinterpret_cast<WPARAM>(fonts[0]),TRUE);SendMessageW(backgroundCheckbox,BM_SETCHECK,BST_CHECKED,0);
        audioButton=CreateWindowW(L"BUTTON",L"音乐律动",WS_CHILD|WS_VISIBLE|WS_TABSTOP|BS_OWNERDRAW,0,0,1,1,settingsPanel,reinterpret_cast<HMENU>(5),instance,nullptr);
        SendMessageW(audioButton,WM_SETFONT,reinterpret_cast<WPARAM>(fonts[0]),TRUE);
        auto strength=CreateWindowW(L"STATIC",L"光强",WS_CHILD|WS_VISIBLE|SS_LEFT,px(16),px(60),px(120),px(20),settingsPanel,nullptr,instance,nullptr);
        SendMessageW(strength,WM_SETFONT,reinterpret_cast<WPARAM>(fonts[0]),TRUE);
        slider=CreateWindowW(TRACKBAR_CLASSW,L"光强",WS_CHILD|WS_VISIBLE|WS_TABSTOP|TBS_NOTICKS,0,0,1,1,settingsPanel,nullptr,instance,nullptr);
        SendMessageW(slider,TBM_SETRANGE,TRUE,MAKELONG(0,150));SendMessageW(slider,TBM_SETPOS,TRUE,70);
        auto sensitivityLabel=CreateWindowW(L"STATIC",L"灵敏度",WS_CHILD|WS_VISIBLE|SS_LEFT,px(16),px(120),px(120),px(20),settingsPanel,nullptr,instance,nullptr);
        SendMessageW(sensitivityLabel,WM_SETFONT,reinterpret_cast<WPARAM>(fonts[0]),TRUE);
        sensitivitySlider=CreateWindowW(TRACKBAR_CLASSW,L"灵敏度",WS_CHILD|WS_VISIBLE|WS_TABSTOP|TBS_NOTICKS,0,0,1,1,settingsPanel,nullptr,instance,nullptr);
        SendMessageW(sensitivitySlider,TBM_SETRANGE,TRUE,MAKELONG(0,200));SendMessageW(sensitivitySlider,TBM_SETPOS,TRUE,100);
        intensityValue=CreateWindowW(L"STATIC",L"",WS_CHILD|WS_VISIBLE|SS_RIGHT,0,0,1,1,settingsPanel,nullptr,instance,nullptr);
        sensitivityValue=CreateWindowW(L"STATIC",L"",WS_CHILD|WS_VISIBLE|SS_RIGHT,0,0,1,1,settingsPanel,nullptr,instance,nullptr);
        SendMessageW(intensityValue,WM_SETFONT,reinterpret_cast<WPARAM>(fonts[0]),TRUE);SendMessageW(sensitivityValue,WM_SETFONT,reinterpret_cast<WPARAM>(fonts[0]),TRUE);updateValues();
        ShowWindow(settingsPanel,SW_HIDE);
        layout();
        D3D12Renderer gpu;RECT r;GetClientRect(canvas,&r);gpu.init(canvas,r.right,r.bottom);renderer=&gpu;
        ShowWindow(mainWindow,show);
        ShowWindow(settingsButton,SW_SHOWNOACTIVATE);
        SetWindowPos(settingsButton,HWND_TOP,0,0,0,0,SWP_NOMOVE|SWP_NOSIZE|SWP_NOACTIVATE|SWP_SHOWWINDOW);
        UpdateWindow(mainWindow);
        previousFrame=std::chrono::steady_clock::now();bool running=true;
        bool lastCaptureFailed=false;
        while(running){
            MSG message;while(PeekMessageW(&message,nullptr,0,0,PM_REMOVE)){
                if(message.message==WM_QUIT){running=false;break;}
                // Preserve native Windows window commands even while a child control has focus.
                if(message.message==WM_SYSKEYDOWN&&message.wParam==VK_F4){SendMessageW(mainWindow,WM_SYSCOMMAND,SC_CLOSE,0);continue;}
                if(message.message==WM_SYSKEYDOWN&&message.wParam==VK_SPACE){SendMessageW(mainWindow,WM_SYSCOMMAND,SC_KEYMENU,L' ');continue;}
                // Arrow keys inside the settings panel keep adjusting its controls.
                if(message.message==WM_KEYDOWN&&(message.wParam==VK_UP||message.wParam==VK_DOWN)&&!IsChild(settingsPanel,GetFocus())){
                    const size_t count=kEffects.size(),next=(selectedEffect+(message.wParam==VK_DOWN?1:count-1))%count;
                    SendMessageW(effectPicker,CB_SETCURSEL,next,0);selectEffect(next);continue;
                }
                TranslateMessage(&message);DispatchMessageW(&message);
            }
            if(!running)break;
            bool captureFailed=audioCapture.failed();
            if(captureFailed!=lastCaptureFailed){lastCaptureFailed=captureFailed;InvalidateRect(audioButton,nullptr,FALSE);SetWindowTextW(audioButton,captureFailed?L"音频设备不可用，正在重试":L"音乐律动");}
            if(!IsIconic(mainWindow)){
                // Every pump is followed by a frame; skipping frames whenever input is queued starves
                // rendering while the window is inactive.
                WaitForSingleObjectEx(gpu.frameReady(),20,FALSE);
                drawFrame();
            }else{MsgWaitForMultipleObjectsEx(0,nullptr,INFINITE,QS_ALLINPUT,MWMO_INPUTAVAILABLE);previousFrame=std::chrono::steady_clock::now();}
        }
        audioCapture.stop();renderer=nullptr;
        for(auto f:fonts)DeleteObject(f);DeleteObject(background);DeleteObject(panelBackground);return 0;
    }catch(const std::exception& e){renderer=nullptr;MessageBoxA(nullptr,e.what(),"Luma renderer error",MB_ICONERROR);return 1;}
}
