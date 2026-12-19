#include "flutter_window.h"

#include <optional>
#include <algorithm>
#include <string>
#include <dwmapi.h>
#include <shellapi.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {
constexpr UINT kTrayMessage = WM_APP + 1;
constexpr int kHotkeyCount = 4;  // 1 toggle, 2 capture, 3 note, 4 task
enum TrayCommand { kOpen = 1, kCapture, kFocus, kTop, kQuit };

const flutter::EncodableMap* Args(const flutter::MethodCall<flutter::EncodableValue>& call) {
  return call.arguments() ? std::get_if<flutter::EncodableMap>(call.arguments()) : nullptr;
}
template <typename T>
std::optional<T> Arg(const flutter::EncodableMap* args, const char* key) {
  if (!args) return std::nullopt;
  const auto it = args->find(flutter::EncodableValue(key));
  if (it == args->end()) return std::nullopt;
  if (const T* value = std::get_if<T>(&it->second)) return *value;
  return std::nullopt;
}
int64_t IntArg(const flutter::EncodableMap* args, const char* key, int64_t fallback) {
  if (auto v = Arg<int32_t>(args, key)) return *v;
  if (auto v = Arg<int64_t>(args, key)) return *v;
  return fallback;
}
std::wstring Wide(const std::string& text) {
  if (text.empty()) return L"";
  const int size = MultiByteToWideChar(CP_UTF8, 0, text.c_str(), -1, nullptr, 0);
  std::wstring out(size, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text.c_str(), -1, out.data(), size);
  out.resize(size - 1);
  return out;
}
void Copy(wchar_t* target, size_t capacity, const std::wstring& text) {
  wcsncpy_s(target, capacity, text.c_str(), _TRUNCATE);
}
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

void FlutterWindow::Send(const std::string& type, int64_t id) {
  if (!platform_channel_) return;
  flutter::EncodableMap event{{flutter::EncodableValue("type"), flutter::EncodableValue(type)},
                              {flutter::EncodableValue("id"), flutter::EncodableValue(id)}};
  platform_channel_->InvokeMethod("event", std::make_unique<flutter::EncodableValue>(event));
}

void FlutterWindow::AddTray() {
  tray_.cbSize = sizeof(tray_);
  tray_.hWnd = GetHandle();
  tray_.uID = 1;
  tray_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  tray_.uCallbackMessage = kTrayMessage;
  tray_.hIcon = LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  Copy(tray_.szTip, ARRAYSIZE(tray_.szTip), L"Island Desk · a little room for your day");
  tray_added_ = Shell_NotifyIcon(NIM_ADD, &tray_) == TRUE;
}

void FlutterWindow::ShowTrayMenu() {
  HMENU menu = CreatePopupMenu();
  AppendMenu(menu, MF_STRING, kOpen, L"Open Island Desk");
  AppendMenu(menu, MF_STRING, kCapture, L"Quick capture\tCtrl+Alt+Space");
  AppendMenu(menu, MF_STRING, kFocus, focus_running_ ? L"Pause focus timer" : L"Start focus timer");
  AppendMenu(menu, MF_STRING | (topmost_ ? MF_CHECKED : 0), kTop, L"Always on top");
  AppendMenu(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenu(menu, MF_STRING, kQuit, L"Quit");
  POINT point;
  GetCursorPos(&point);
  SetForegroundWindow(GetHandle());
  const int command = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, point.x, point.y, 0, GetHandle(), nullptr);
  DestroyMenu(menu);
  if (command) Send("tray", command);
}

void FlutterWindow::Place(const std::string& mode, int offset_y) {
  HWND hwnd = GetHandle();
  // The island follows the monitor the pointer is on, like the desktop version.
  POINT cursor;
  GetCursorPos(&cursor);
  MONITORINFO info{sizeof(info)};
  GetMonitorInfo(MonitorFromPoint(cursor, MONITOR_DEFAULTTOPRIMARY), &info);
  const RECT area = info.rcWork;
  const UINT dpi = GetDpiForWindow(hwnd);
  const auto scale = [dpi](int value) { return MulDiv(value, dpi, 96); };
  int width = 1000, height = 720;
  if (mode == "compact") { width = 360; height = 52; }
  else if (mode == "preview") { width = 420; height = 330; }
  else if (mode == "capture") { width = 560; height = 150; }
  width = (std::min)(scale(width), static_cast<int>(area.right - area.left));
  height = (std::min)(scale(height), static_cast<int>(area.bottom - area.top));
  const int x = area.left + (area.right - area.left - width) / 2;
  const int y = area.top + (std::min)(scale(offset_y), static_cast<int>(area.bottom - area.top - height));
  SetWindowPos(hwnd, topmost_ ? HWND_TOPMOST : HWND_NOTOPMOST, x, y, width, height,
               SWP_SHOWWINDOW | SWP_FRAMECHANGED);
  if (mode == "expanded" || mode == "capture") {
    SetForegroundWindow(hwnd);
    if (flutter_controller_) SetFocus(flutter_controller_->view()->GetNativeWindow());
  }
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }
  HWND hwnd = GetHandle();
  // A borderless island: no title bar, no taskbar button, rounded corners on Windows 11.
  SetWindowLongPtr(hwnd, GWL_STYLE, WS_POPUP | WS_CLIPCHILDREN);
  SetWindowLongPtr(hwnd, GWL_EXSTYLE, WS_EX_TOOLWINDOW);
  const DWORD round = 2;  // DWMWCP_ROUND
  DwmSetWindowAttribute(hwnd, 33 /* DWMWA_WINDOW_CORNER_PREFERENCE */, &round, sizeof(round));
  SetWindowText(hwnd, L"Island Desk");

  RECT frame = GetClientArea();
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  platform_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "islanddesk/platform",
      &flutter::StandardMethodCodec::GetInstance());
  platform_channel_->SetMethodCallHandler([this](
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    const auto* args = Args(call);
    const std::string& method = call.method_name();
    if (method == "window") {
      // Older callers pass {compact: bool}.
      std::string mode = Arg<std::string>(args, "mode").value_or(
          Arg<bool>(args, "compact").value_or(false) ? "compact" : "expanded");
      if (auto top = Arg<bool>(args, "topmost")) topmost_ = *top;
      Place(mode, static_cast<int>(IntArg(args, "offsetY", 5)));
      result->Success();
    } else if (method == "hotkey") {
      // {id: 1-4, modifiers: MOD_* flags, key: virtual-key code}; returns whether Windows accepted it.
      const int id = static_cast<int>(IntArg(args, "id", 0));
      if (id < 1 || id > kHotkeyCount) { result->Error("hotkey", "Unknown shortcut."); return; }
      UnregisterHotKey(GetHandle(), id);
      const UINT modifiers = static_cast<UINT>(IntArg(args, "modifiers", 0)) | MOD_NOREPEAT;
      const UINT key = static_cast<UINT>(IntArg(args, "key", 0));
      result->Success(flutter::EncodableValue(key != 0 && RegisterHotKey(GetHandle(), id, modifiers, key) == TRUE));
    } else if (method == "notify") {
      if (!tray_added_) { result->Success(flutter::EncodableValue(false)); return; }
      NOTIFYICONDATA note = tray_;
      note.uFlags = NIF_INFO;
      note.dwInfoFlags = NIIF_USER | NIIF_LARGE_ICON;
      note.hBalloonIcon = tray_.hIcon;
      Copy(note.szInfoTitle, ARRAYSIZE(note.szInfoTitle), Wide(Arg<std::string>(args, "title").value_or("Island Desk")));
      Copy(note.szInfo, ARRAYSIZE(note.szInfo), Wide(Arg<std::string>(args, "text").value_or("")));
      result->Success(flutter::EncodableValue(Shell_NotifyIcon(NIM_MODIFY, &note) == TRUE));
    } else if (method == "focusState") {
      focus_running_ = Arg<bool>(args, "running").value_or(false);
      result->Success();
    } else if (method == "startup") {
      // Launch at sign-in through the per-user Run key; no admin rights needed.
      const bool enabled = Arg<bool>(args, "enabled").value_or(false);
      HKEY key;
      if (RegOpenKeyEx(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Run", 0, KEY_SET_VALUE, &key) != ERROR_SUCCESS) {
        result->Error("startup", "Windows did not allow changing startup apps.");
        return;
      }
      LSTATUS status;
      if (enabled) {
        wchar_t path[MAX_PATH];
        GetModuleFileName(nullptr, path, MAX_PATH);
        const std::wstring command = L"\"" + std::wstring(path) + L"\"";
        status = RegSetValueEx(key, L"Island Desk", 0, REG_SZ, reinterpret_cast<const BYTE*>(command.c_str()),
                               static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t)));
      } else {
        status = RegDeleteValue(key, L"Island Desk");
        if (status == ERROR_FILE_NOT_FOUND) status = ERROR_SUCCESS;
      }
      RegCloseKey(key);
      if (status == ERROR_SUCCESS) result->Success();
      else result->Error("startup", "Windows did not allow changing startup apps.");
    } else if (method == "quit") {
      quitting_ = true;
      result->Success();
      PostMessage(GetHandle(), WM_CLOSE, 0, 0);
    } else {
      result->NotImplemented();
    }
  });
  AddTray();

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });
  flutter_controller_->ForceRedraw();
  return true;
}

void FlutterWindow::OnDestroy() {
  for (int id = 1; id <= kHotkeyCount; id++) UnregisterHotKey(GetHandle(), id);
  if (tray_added_) Shell_NotifyIcon(NIM_DELETE, &tray_);
  tray_added_ = false;
  platform_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }
  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  switch (message) {
    case WM_CLOSE:
      // Closing folds the island back; Quit (tray) really exits after the workspace is saved.
      if (!quitting_) { Send("close"); return 0; }
      break;
    case WM_APP + 2:  // second launch
      Send("tray", kOpen);
      return 0;
    case WM_HOTKEY:
      Send("hotkey", static_cast<int64_t>(wparam));
      return 0;
    case WM_ACTIVATE:
      if (LOWORD(wparam) == WA_INACTIVE) Send("blur");
      break;
    case kTrayMessage:
      if (LOWORD(lparam) == WM_LBUTTONUP) Send("tray", kOpen);
      else if (LOWORD(lparam) == WM_RBUTTONUP || LOWORD(lparam) == WM_CONTEXTMENU) ShowTrayMenu();
      return 0;
    case WM_DISPLAYCHANGE:
    case WM_SETTINGCHANGE:
      Send("display");
      break;
  }
  if (message == RegisterWindowMessage(L"TaskbarCreated") && tray_added_) {
    Shell_NotifyIcon(NIM_ADD, &tray_);  // Explorer restarted.
  }
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam, lparam);
    if (result) {
      return *result;
    }
  }
  if (message == WM_FONTCHANGE && flutter_controller_) {
    flutter_controller_->engine()->ReloadSystemFonts();
  }
  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
