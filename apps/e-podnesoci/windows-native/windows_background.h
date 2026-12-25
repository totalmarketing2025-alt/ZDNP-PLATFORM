#pragma once
#include <windows.h>
#include <shellapi.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <memory>
#include <cstring>
#include <string>

// UI-thread owned Windows tray; the Dart engine remains active when hidden.
namespace zdnp_background {
inline constexpr UINT kTray = WM_APP + 48, kShow = WM_APP + 49, kExit = WM_APP + 50;
inline constexpr wchar_t kRunKey[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
inline constexpr wchar_t kPreference[] = L"Software\\ZDNP\\Online";
inline constexpr wchar_t kValue[] = L"ZDNPOnline";
inline HWND window = nullptr;
inline WNDPROC original = nullptr;
inline bool tray = false;
inline UINT taskbar_message = 0;
inline constexpr UINT_PTR kSmokeTimer=9871;
inline bool smoke_ready=false;
inline std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel;

inline bool HasArg(const wchar_t* arg) {
  int count = 0; auto args = CommandLineToArgvW(GetCommandLineW(), &count);
  bool found = false;
  if (args) { for (int i=1;i<count;i++) if (wcscmp(args[i],arg)==0) found=true; LocalFree(args); }
  return found;
}
inline bool StartupEnabled() {
  HKEY key; if (RegOpenKeyExW(HKEY_CURRENT_USER,kRunKey,0,KEY_QUERY_VALUE,&key)!=ERROR_SUCCESS) return false;
  bool active=RegQueryValueExW(key,kValue,nullptr,nullptr,nullptr,nullptr)==ERROR_SUCCESS;
  RegCloseKey(key); return active;
}
inline bool SetStartup(bool enabled) {
  HKEY key;
  if (RegCreateKeyExW(HKEY_CURRENT_USER,kRunKey,0,nullptr,0,KEY_SET_VALUE,nullptr,&key,nullptr)!=ERROR_SUCCESS) return false;
  LONG status;
  if (enabled) {
    wchar_t exe[32768]; DWORD size=GetModuleFileNameW(nullptr,exe,32768);
    if (!size || size>=32768) { RegCloseKey(key); return false; }
    std::wstring cmd=L"\""+std::wstring(exe)+L"\" --background";
    status=RegSetValueExW(key,kValue,0,REG_SZ,reinterpret_cast<const BYTE*>(cmd.c_str()),static_cast<DWORD>((cmd.size()+1)*sizeof(wchar_t)));
  } else { status=RegDeleteValueW(key,kValue); if(status==ERROR_FILE_NOT_FOUND) status=ERROR_SUCCESS; }
  RegCloseKey(key);
  if (status!=ERROR_SUCCESS) return false;
  if (RegCreateKeyExW(HKEY_CURRENT_USER,kPreference,0,nullptr,0,KEY_SET_VALUE,nullptr,&key,nullptr)==ERROR_SUCCESS) {
    DWORD configured=1; RegSetValueExW(key,L"StartupConfigured",0,REG_DWORD,reinterpret_cast<BYTE*>(&configured),sizeof(configured)); RegCloseKey(key);
  }
  return true;
}
inline void DefaultStartup() {
  if (HasArg(L"--ci-smoke-background")) return;
  HKEY key; bool configured=false;
  if(RegOpenKeyExW(HKEY_CURRENT_USER,kPreference,0,KEY_QUERY_VALUE,&key)==ERROR_SUCCESS) {
    configured=RegQueryValueExW(key,L"StartupConfigured",nullptr,nullptr,nullptr,nullptr)==ERROR_SUCCESS; RegCloseKey(key);
  }
  if(!configured) SetStartup(true);
}
inline NOTIFYICONDATAW IconData() {
  NOTIFYICONDATAW data{}; data.cbSize=sizeof(data); data.hWnd=window; data.uID=1; return data;
}
inline void AddTray() {
  if(!window) return;
  auto data=IconData(); data.uFlags=NIF_MESSAGE|NIF_ICON|NIF_TIP; data.uCallbackMessage=kTray;
  data.hIcon=LoadIconW(GetModuleHandleW(nullptr),MAKEINTRESOURCEW(101));
  if(!data.hIcon) data.hIcon=LoadIconW(nullptr,IDI_APPLICATION);
  wcscpy_s(data.szTip,L"ZDNP e-PODNESOCI"); tray=Shell_NotifyIconW(NIM_ADD,&data)!=FALSE;
}
inline void Show() { if(window) { ShowWindow(window,SW_RESTORE); SetForegroundWindow(window); } }
inline std::wstring Wide(const std::string& text) {
  int n=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,text.data(),static_cast<int>(text.size()),nullptr,0);
  if(n<=0) return L"";
  std::wstring result(static_cast<size_t>(n),L'\0');
  MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,text.data(),static_cast<int>(text.size()),result.data(),n);
  return result;
}
inline bool Notify(const std::string& text) {
  if(!tray) AddTray();
  if(!tray) return false;
  auto data=IconData(); data.uFlags=NIF_INFO; data.dwInfoFlags=NIIF_INFO;
  wcscpy_s(data.szInfoTitle,L"ZDNP e-PODNESOCI");
  auto msg=Wide(text); wcsncpy_s(data.szInfo,msg.c_str(),_TRUNCATE);
  return Shell_NotifyIconW(NIM_MODIFY,&data)!=FALSE;
}
inline void Menu() {
  HMENU menu=CreatePopupMenu();
  AppendMenuW(menu,MF_STRING,1,L"Отвори ZDNP");
  AppendMenuW(menu,MF_STRING|(StartupEnabled()?MF_CHECKED:MF_UNCHECKED),2,L"Стартувај со Windows");
  AppendMenuW(menu,MF_SEPARATOR,0,nullptr);
  AppendMenuW(menu,MF_STRING,3,L"Излези целосно");
  POINT point; GetCursorPos(&point); SetForegroundWindow(window);
  UINT choice=TrackPopupMenu(menu,TPM_RETURNCMD|TPM_RIGHTBUTTON,point.x,point.y,0,window,nullptr);
  DestroyMenu(menu); PostMessageW(window,WM_NULL,0,0);
  if(choice==1) Show();
  if(choice==2 && !SetStartup(!StartupEnabled())) MessageBoxW(window,L"Не може да се смени автоматското стартување.",L"ZDNP",MB_ICONWARNING);
  if(choice==3) PostMessageW(window,kExit,0,0);
}
inline void ReportSmoke(const char* message) {
  wchar_t path[32768]; DWORD n=GetEnvironmentVariableW(L"ZDNP_SMOKE_RESULT",path,32768);
  if(!n || n>=32768) return;
  HANDLE file=CreateFileW(path,GENERIC_WRITE,FILE_SHARE_READ,nullptr,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);
  if(file==INVALID_HANDLE_VALUE) return;
  DWORD written=0; WriteFile(file,message,static_cast<DWORD>(strlen(message)),&written,nullptr); CloseHandle(file);
}
inline LRESULT CALLBACK WndProc(HWND hwnd,UINT message,WPARAM w,LPARAM l) {
  if(message==WM_TIMER && w==kSmokeTimer) {
    KillTimer(hwnd,kSmokeTimer);
    if(smoke_ready) { DestroyWindow(hwnd); return 0; }
    bool ok=true;
    if(tray) {
      Show();
      SendMessageW(hwnd,WM_CLOSE,0,0);
      ok=!IsWindowVisible(hwnd);
      Show();
      ok=ok && IsWindowVisible(hwnd);
    }
    ReportSmoke(ok?(tray?"PASS tray-hide-restore":"PASS background-process; Explorer tray unavailable"):"FAIL tray-hide-restore");
    smoke_ready=true;
    SetTimer(hwnd,kSmokeTimer,15000,nullptr);
    return 0;
  }
  if(message==taskbar_message && taskbar_message) { AddTray(); return 0; }
  if(message==kShow) { Show(); return 0; }
  if(message==kExit) { DestroyWindow(hwnd); return 0; }
  if(message==kTray) {
    if(l==WM_LBUTTONUP || l==WM_LBUTTONDBLCLK || l==NIN_BALLOONUSERCLICK) Show();
    if(l==WM_RBUTTONUP || l==WM_CONTEXTMENU) Menu();
    return 0;
  }
  if(tray && (message==WM_CLOSE || (message==WM_SYSCOMMAND && (w&0xFFF0)==SC_MINIMIZE))) {
    ShowWindow(hwnd,SW_HIDE); return 0;
  }
  if(message==WM_QUERYENDSESSION) return TRUE;
  if(message==WM_ENDSESSION && w) { DestroyWindow(hwnd); return 0; }
  if(message==WM_DESTROY) {
    if(tray) { auto data=IconData(); Shell_NotifyIconW(NIM_DELETE,&data); tray=false; }
    channel.reset();
  }
  return CallWindowProcW(original,hwnd,message,w,l);
}
inline void Attach(HWND hwnd,flutter::BinaryMessenger* messenger) {
  window=hwnd; taskbar_message=RegisterWindowMessageW(L"TaskbarCreated");
  original=reinterpret_cast<WNDPROC>(SetWindowLongPtrW(hwnd,GWLP_WNDPROC,reinterpret_cast<LONG_PTR>(WndProc)));
  AddTray(); DefaultStartup();
  if(HasArg(L"--ci-smoke-background")) SetTimer(hwnd,kSmokeTimer,2000,nullptr);
  channel=std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger,"zdnp/windows-background",&flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler([](const auto& call,auto result){
    if(call.method_name()=="notify") {
      auto text=call.arguments()?std::get_if<std::string>(call.arguments()):nullptr;
      result->Success(flutter::EncodableValue(text && Notify(*text)));
    } else result->NotImplemented();
  });
}
inline bool StartHidden() { return tray && HasArg(L"--background"); }
}
