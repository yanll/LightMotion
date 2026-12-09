#define UNICODE
#define _UNICODE
#include <windows.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <string>
#include <fstream>
#include <filesystem>
#include "payload.generated.h"
#if defined(_M_IX86) || defined(__i386__)
static constexpr wchar_t kArchitecture[] = L"x86";
#else
static constexpr wchar_t kArchitecture[] = L"ARM64";
#endif
static void regString(HKEY key,const wchar_t* name,const std::wstring& value){RegSetValueExW(key,name,0,REG_SZ,reinterpret_cast<const BYTE*>(value.c_str()),DWORD((value.size()+1)*sizeof(wchar_t)));}
int WINAPI wWinMain(HINSTANCE,HINSTANCE,PWSTR,int){
 if(MessageBoxW(nullptr,(std::wstring(L"将为当前用户安装「光影动效」")+kArchitecture+L"。\n安装后可在开始菜单打开。").c_str(),L"光影动效安装程序",MB_OKCANCEL|MB_ICONINFORMATION)!=IDOK)return 0;
 try {
  PWSTR local=nullptr;HRESULT hr=SHGetKnownFolderPath(FOLDERID_LocalAppData,0,nullptr,&local);if(FAILED(hr))return 1;
  std::wstring folder=std::wstring(local)+L"\\Programs\\Luma";CoTaskMemFree(local);
  std::filesystem::create_directories(folder);
  std::wstring exe=folder+L"\\Luma.exe";
  {std::ofstream out(std::filesystem::path(exe),std::ios::binary);out.write(reinterpret_cast<const char*>(kPayload),sizeof(kPayload));if(!out)throw 1;}
  PWSTR programs=nullptr;SHGetKnownFolderPath(FOLDERID_Programs,0,nullptr,&programs);std::wstring linkPath=std::wstring(programs)+L"\\光影动效.lnk";CoTaskMemFree(programs);
  CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
  IShellLinkW* link=nullptr;
  if(SUCCEEDED(CoCreateInstance(CLSID_ShellLink,nullptr,CLSCTX_INPROC_SERVER,IID_IShellLinkW,reinterpret_cast<void**>(&link)))){
   link->SetPath(exe.c_str());link->SetWorkingDirectory(folder.c_str());link->SetDescription(L"光影动效 · 实时生命光环");IPersistFile* file=nullptr;
   if(SUCCEEDED(link->QueryInterface(IID_IPersistFile,reinterpret_cast<void**>(&file)))){file->Save(linkPath.c_str(),TRUE);file->Release();}link->Release();
  }
  CoUninitialize();
  auto quote=[](std::wstring s){size_t p=0;while((p=s.find(L"'",p))!=std::wstring::npos){s.insert(p,L"'");p+=2;}return s;};
  std::wstring uninstallCommand=L"Stop-Process -Name Luma -ErrorAction SilentlyContinue; Remove-Item -LiteralPath '"+quote(linkPath)+L"' -Force -ErrorAction SilentlyContinue; Remove-Item 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Luma' -Force -ErrorAction SilentlyContinue; Remove-Item -LiteralPath '"+quote(folder)+L"' -Recurse -Force";
  HKEY key;RegCreateKeyExW(HKEY_CURRENT_USER,L"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Luma",0,nullptr,0,KEY_WRITE,nullptr,&key,nullptr);
  regString(key,L"DisplayName",std::wstring(L"光影动效 (")+kArchitecture+L")");regString(key,L"DisplayVersion",L"0.2.0");regString(key,L"Publisher",L"Luma");regString(key,L"InstallLocation",folder);regString(key,L"DisplayIcon",exe);
  regString(key,L"UninstallString",L"powershell.exe -NoProfile -Command \""+uninstallCommand+L"\"");RegCloseKey(key);
  if(MessageBoxW(nullptr,L"安装完成。现在打开光影动效？",L"光影动效",MB_YESNO|MB_ICONINFORMATION)==IDYES)ShellExecuteW(nullptr,L"open",exe.c_str(),nullptr,folder.c_str(),SW_SHOWNORMAL);
  return 0;
 }catch(...){MessageBoxW(nullptr,L"安装失败，请关闭正在运行的光影动效后重试。",L"光影动效",MB_ICONERROR);return 1;}
}
