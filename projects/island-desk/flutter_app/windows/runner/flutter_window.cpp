#include "flutter_window.h"

#include <cmath>
#include <optional>
#include <algorithm>
#include <string>
#include <dwmapi.h>
#include <shellapi.h>
#include <windowsx.h>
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
std::string Narrow(const std::wstring& text) {
  if (text.empty()) return "";
  const int size = WideCharToMultiByte(CP_UTF8, 0, text.c_str(), -1, nullptr, 0, nullptr, nullptr);
  std::string out(size, '\0');
  WideCharToMultiByte(CP_UTF8, 0, text.c_str(), -1, out.data(), size, nullptr, nullptr);
  out.resize(size - 1);
  return out;
}
// Edit controls want CRLF line breaks; the workspace stores LF.
std::wstring ToCrlf(const std::wstring& text) {
  std::wstring out;
  for (wchar_t c : text) { if (c == L'\n') out += L"\r\n"; else if (c != L'\r') out += c; }
  return out;
}
std::wstring FromCrlf(const std::wstring& text) {
  std::wstring out;
  for (wchar_t c : text) if (c != L'\r') out += c;
  return out;
}
constexpr int kStickyBar = 30, kStickyEdit = 100;
// Clay colours, matching the app: a soft plum body, lilac title bar, light text.
constexpr COLORREF kStickyPaper = RGB(60, 51, 85), kStickyBarTop = RGB(216, 196, 255),
                   kStickyBarBottom = RGB(180, 154, 231), kStickyBarInk = RGB(42, 28, 61), kStickyInk = RGB(252, 244, 255),
                   kStickyHover = RGB(160, 134, 214);
constexpr UINT_PTR kStickyTimer = 7;
// Motion: open = fade in and rise, close = fade out and sink, drag = slight see-through lift.
enum class StickyAnim { none, open, close, lift, drop };
struct Sticky {
  FlutterWindow* owner;
  std::string id;
  std::wstring title;
  HWND edit = nullptr;
  bool updating = false;
  bool hover_close = false;
  StickyAnim anim = StickyAnim::none;
  ULONGLONG started = 0;
  int from_alpha = 0, to_alpha = 255, rest_y = 0, alpha = 0;
};
double EaseOut(double t) { return 1 - (1 - t) * (1 - t) * (1 - t); }
void StartStickyAnim(HWND hwnd, Sticky* sticky, StickyAnim anim, int to_alpha) {
  sticky->anim = anim;
  sticky->started = GetTickCount64();
  sticky->from_alpha = sticky->alpha;
  sticky->to_alpha = to_alpha;
  SetTimer(hwnd, kStickyTimer, 10, nullptr);
}
void Gradient(HDC dc, RECT rect, COLORREF top, COLORREF bottom) {
  const int h = std::max(1, static_cast<int>(rect.bottom - rect.top));
  for (int y = 0; y < h; y++) {
    const double t = static_cast<double>(y) / h;
    auto mix = [t](int a, int b) { return static_cast<BYTE>(a + (b - a) * t); };
    HBRUSH brush = CreateSolidBrush(RGB(mix(GetRValue(top), GetRValue(bottom)), mix(GetGValue(top), GetGValue(bottom)),
                                        mix(GetBValue(top), GetBValue(bottom))));
    RECT line{rect.left, rect.top + y, rect.right, rect.top + y + 1};
    FillRect(dc, &line, brush);
    DeleteObject(brush);
  }
}
HFONT StickyFont(bool bold) {
  static HFONT regular = nullptr, heavy = nullptr;
  HFONT& font = bold ? heavy : regular;
  if (!font) {
    const int height = -MulDiv(bold ? 10 : 11, GetDpiForSystem(), 72);
    font = CreateFont(height, 0, 0, 0, bold ? FW_SEMIBOLD : FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0,
                      CLEARTYPE_QUALITY, 0, L"Segoe UI");
  }
  return font;
}
int Dip(int physical) { return MulDiv(physical, 96, GetDpiForSystem()); }
int Px(int dip) { return MulDiv(dip, GetDpiForSystem(), 96); }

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

void FlutterWindow::SendMap(flutter::EncodableMap event) {
  if (!platform_channel_) return;
  platform_channel_->InvokeMethod("event", std::make_unique<flutter::EncodableValue>(std::move(event)));
}

void FlutterWindow::OpenSticky(const std::string& id, const std::wstring& title, const std::wstring& body,
                               int x, int y, int width, int height) {
  const std::wstring text = ToCrlf(body);
  if (auto found = stickies_.find(id); found != stickies_.end()) {
    // Already on the desktop: refresh the text only if it changed elsewhere (avoids moving the caret).
    auto* sticky = reinterpret_cast<Sticky*>(GetWindowLongPtr(found->second, GWLP_USERDATA));
    sticky->title = title.empty() ? L"Note" : title;
    const int length = GetWindowTextLength(sticky->edit);
    std::wstring current(length + 1, L'\0');
    GetWindowText(sticky->edit, current.data(), length + 1);
    current.resize(length);
    if (current != text) {
      sticky->updating = true;
      SetWindowText(sticky->edit, text.c_str());
      sticky->updating = false;
    }
    InvalidateRect(found->second, nullptr, TRUE);
    return;
  }
  static bool registered = false;
  if (!registered) {
    WNDCLASS wc{};
    wc.lpfnWndProc = StickyProc;
    wc.hInstance = GetModuleHandle(nullptr);
    wc.lpszClassName = L"IslandDeskSticky";
    wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
    wc.hIcon = LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
    RegisterClass(&wc);
    registered = true;
  }
  RECT rect{Px(x), Px(y), Px(x + width), Px(y + height)};
  // If its monitor was unplugged, bring the note onto a screen that is still there.
  if (!MonitorFromRect(&rect, MONITOR_DEFAULTTONULL)) {
    MONITORINFO info{sizeof(info)};
    GetMonitorInfo(MonitorFromWindow(GetHandle(), MONITOR_DEFAULTTOPRIMARY), &info);
    const int w = rect.right - rect.left, h = rect.bottom - rect.top;
    rect.left = info.rcWork.left + Px(80); rect.top = info.rcWork.top + Px(120);
    rect.right = rect.left + w; rect.bottom = rect.top + h;
  }
  auto* sticky = new Sticky{this, id, title.empty() ? L"Note" : title};
  HWND hwnd = CreateWindowEx(WS_EX_TOOLWINDOW | WS_EX_LAYERED | WS_EX_TOPMOST, L"IslandDeskSticky", sticky->title.c_str(),
                             WS_POPUP | WS_THICKFRAME | WS_CLIPCHILDREN, rect.left, rect.top,
                             rect.right - rect.left, rect.bottom - rect.top, nullptr, nullptr,
                             GetModuleHandle(nullptr), sticky);
  if (!hwnd) { delete sticky; return; }
  const DWORD round = 2;
  DwmSetWindowAttribute(hwnd, 33, &round, sizeof(round));
  sticky->updating = true;
  SetWindowText(sticky->edit, text.c_str());
  sticky->updating = false;
  stickies_[id] = hwnd;
  sticky->rest_y = rect.top;
  sticky->alpha = 0;
  SetLayeredWindowAttributes(hwnd, 0, 0, LWA_ALPHA);
  SetWindowPos(hwnd, nullptr, rect.left, rect.top + Px(16), 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
  ShowWindow(hwnd, SW_SHOWNOACTIVATE);
  StartStickyAnim(hwnd, sticky, StickyAnim::open, 255);
  // Report the final position in case it was moved onto a visible screen.
  sticky->owner->SendMap({{flutter::EncodableValue("type"), flutter::EncodableValue("sticky-bounds")},
                          {flutter::EncodableValue("note"), flutter::EncodableValue(id)},
                          {flutter::EncodableValue("x"), flutter::EncodableValue(Dip(rect.left))},
                          {flutter::EncodableValue("y"), flutter::EncodableValue(Dip(rect.top))},
                          {flutter::EncodableValue("width"), flutter::EncodableValue(Dip(rect.right - rect.left))},
                          {flutter::EncodableValue("height"), flutter::EncodableValue(Dip(rect.bottom - rect.top))}});
}

void FlutterWindow::CloseSticky(const std::string& id, bool animate) {
  if (auto found = stickies_.find(id); found != stickies_.end()) {
    HWND hwnd = found->second;
    stickies_.erase(found);
    auto* sticky = reinterpret_cast<Sticky*>(GetWindowLongPtr(hwnd, GWLP_USERDATA));
    if (!animate || !sticky) { DestroyWindow(hwnd); return; }
    RECT window;
    GetWindowRect(hwnd, &window);
    sticky->rest_y = window.top;
    EnableWindow(hwnd, FALSE);
    StartStickyAnim(hwnd, sticky, StickyAnim::close, 0);  // destroys itself when faded out
  }
}

LRESULT CALLBACK FlutterWindow::StickyProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == WM_NCCREATE) {
    auto* created = reinterpret_cast<Sticky*>(reinterpret_cast<CREATESTRUCT*>(lparam)->lpCreateParams);
    SetWindowLongPtr(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(created));
  }
  auto* sticky = reinterpret_cast<Sticky*>(GetWindowLongPtr(hwnd, GWLP_USERDATA));
  if (!sticky) return DefWindowProc(hwnd, message, wparam, lparam);
  RECT client;
  GetClientRect(hwnd, &client);
  const int bar = Px(kStickyBar);
  const RECT close{client.right - bar, 0, client.right, bar};
  switch (message) {
    case WM_CREATE:
      sticky->edit = CreateWindowEx(0, L"EDIT", L"",
                                    WS_CHILD | WS_VISIBLE | ES_MULTILINE | ES_AUTOVSCROLL | ES_WANTRETURN,
                                    0, 0, 0, 0, hwnd, reinterpret_cast<HMENU>(static_cast<INT_PTR>(kStickyEdit)),
                                    GetModuleHandle(nullptr), nullptr);
      SendMessage(sticky->edit, WM_SETFONT, reinterpret_cast<WPARAM>(StickyFont(false)), TRUE);
      SendMessage(sticky->edit, EM_SETMARGINS, EC_LEFTMARGIN | EC_RIGHTMARGIN, MAKELPARAM(Px(10), Px(6)));
      return 0;
    case WM_SIZE:
      MoveWindow(sticky->edit, Px(4), bar + Px(2), LOWORD(lparam) - Px(8), HIWORD(lparam) - bar - Px(6), TRUE);
      InvalidateRect(hwnd, nullptr, TRUE);
      return 0;
    case WM_GETMINMAXINFO: {
      auto* limits = reinterpret_cast<MINMAXINFO*>(lparam);
      limits->ptMinTrackSize = {Px(160), Px(120)};
      limits->ptMaxTrackSize = {Px(2000), Px(2000)};
      return 0;
    }
    case WM_NCCALCSIZE:
      if (wparam) return 0;  // whole window is client area; the thick frame still resizes
      break;
    case WM_NCHITTEST: {
      POINT point{GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      ScreenToClient(hwnd, &point);
      const int edge = Px(6);
      const bool left = point.x < edge, right = point.x >= client.right - edge;
      const bool top = point.y < edge, bottom = point.y >= client.bottom - edge;
      if (top && left) return HTTOPLEFT;
      if (top && right) return HTTOPRIGHT;
      if (bottom && left) return HTBOTTOMLEFT;
      if (bottom && right) return HTBOTTOMRIGHT;
      if (left) return HTLEFT;
      if (right) return HTRIGHT;
      if (top) return HTTOP;
      if (bottom) return HTBOTTOM;
      if (point.y < bar) return PtInRect(&close, point) ? HTCLIENT : HTCAPTION;
      return HTCLIENT;
    }
    case WM_TIMER: {
      if (wparam != kStickyTimer) break;
      const double length = sticky->anim == StickyAnim::open ? 240.0 : sticky->anim == StickyAnim::close ? 170.0 : 140.0;
      const double t = std::min(1.0, (GetTickCount64() - sticky->started) / length);
      const double e = EaseOut(t);
      sticky->alpha = static_cast<int>(sticky->from_alpha + (sticky->to_alpha - sticky->from_alpha) * e);
      SetLayeredWindowAttributes(hwnd, 0, static_cast<BYTE>(sticky->alpha), LWA_ALPHA);
      if (sticky->anim == StickyAnim::open || sticky->anim == StickyAnim::close) {
        RECT window;
        GetWindowRect(hwnd, &window);
        const int offset = sticky->anim == StickyAnim::open ? static_cast<int>(Px(16) * (1 - e)) : static_cast<int>(Px(10) * e);
        SetWindowPos(hwnd, nullptr, window.left, sticky->rest_y + offset, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
      }
      if (t >= 1) {
        KillTimer(hwnd, kStickyTimer);
        const bool closing = sticky->anim == StickyAnim::close;
        sticky->anim = StickyAnim::none;
        if (closing) DestroyWindow(hwnd);
      }
      return 0;
    }
    case WM_ENTERSIZEMOVE:
      if (sticky->anim == StickyAnim::none || sticky->anim == StickyAnim::drop) StartStickyAnim(hwnd, sticky, StickyAnim::lift, 215);
      return 0;
    case WM_MOUSEMOVE: {
      POINT point{GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      const bool over = PtInRect(&close, point) != FALSE;
      if (over != sticky->hover_close) {
        sticky->hover_close = over;
        InvalidateRect(hwnd, &close, FALSE);
        TRACKMOUSEEVENT track{sizeof(track), TME_LEAVE, hwnd, 0};
        TrackMouseEvent(&track);
      }
      return 0;
    }
    case WM_MOUSELEAVE:
      if (sticky->hover_close) {
        sticky->hover_close = false;
        InvalidateRect(hwnd, &close, FALSE);
      }
      return 0;
    case WM_LBUTTONUP: {
      POINT point{GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      if (PtInRect(&close, point)) {
        sticky->owner->SendMap({{flutter::EncodableValue("type"), flutter::EncodableValue("sticky-close")},
                                {flutter::EncodableValue("note"), flutter::EncodableValue(sticky->id)}});
      }
      return 0;
    }
    case WM_ERASEBKGND:
      return 1;
    case WM_PAINT: {
      PAINTSTRUCT paint;
      HDC window_dc = BeginPaint(hwnd, &paint);
      // Paint off-screen first so resizing and hover never flicker.
      HDC dc = CreateCompatibleDC(window_dc);
      HBITMAP bitmap = CreateCompatibleBitmap(window_dc, client.right, client.bottom);
      HGDIOBJ old = SelectObject(dc, bitmap);
      HBRUSH body = CreateSolidBrush(kStickyPaper);
      FillRect(dc, &client, body);
      DeleteObject(body);
      Gradient(dc, RECT{0, 0, client.right, bar}, kStickyBarTop, kStickyBarBottom);
      // A soft highlight on the bar's top edge and a shade under it, for the clay lip.
      HPEN lip = CreatePen(PS_SOLID, 1, RGB(236, 226, 255)), shade = CreatePen(PS_SOLID, 1, RGB(40, 32, 58));
      HGDIOBJ old_pen = SelectObject(dc, lip);
      MoveToEx(dc, 0, 0, nullptr); LineTo(dc, client.right, 0);
      SelectObject(dc, shade);
      MoveToEx(dc, 0, bar, nullptr); LineTo(dc, client.right, bar);
      SelectObject(dc, old_pen);
      DeleteObject(lip); DeleteObject(shade);
      if (sticky->hover_close) {
        HBRUSH hover = CreateSolidBrush(kStickyHover);
        HGDIOBJ old_brush = SelectObject(dc, hover);
        HGDIOBJ none = SelectObject(dc, GetStockObject(NULL_PEN));
        const int inset = Px(5);
        RoundRect(dc, close.left + inset, close.top + inset, close.right - inset, close.bottom - inset, Px(10), Px(10));
        SelectObject(dc, old_brush); SelectObject(dc, none);
        DeleteObject(hover);
      }
      SetBkMode(dc, TRANSPARENT);
      SetTextColor(dc, kStickyBarInk);
      SelectObject(dc, StickyFont(true));
      RECT title{Px(12), 0, client.right - bar, bar};
      DrawText(dc, sticky->title.c_str(), -1, &title, DT_SINGLELINE | DT_VCENTER | DT_END_ELLIPSIS | DT_NOPREFIX);
      RECT cross = close;
      DrawText(dc, L"\u00d7", -1, &cross, DT_SINGLELINE | DT_VCENTER | DT_CENTER);
      BitBlt(window_dc, 0, 0, client.right, client.bottom, dc, 0, 0, SRCCOPY);
      SelectObject(dc, old);
      DeleteObject(bitmap);
      DeleteDC(dc);
      EndPaint(hwnd, &paint);
      return 0;
    }
    case WM_CTLCOLOREDIT: {
      static HBRUSH paper = CreateSolidBrush(kStickyPaper);
      SetBkColor(reinterpret_cast<HDC>(wparam), kStickyPaper);
      SetTextColor(reinterpret_cast<HDC>(wparam), kStickyInk);
      return reinterpret_cast<LRESULT>(paper);
    }
    case WM_COMMAND:
      if (LOWORD(wparam) == kStickyEdit && HIWORD(wparam) == EN_CHANGE && !sticky->updating) {
        const int length = GetWindowTextLength(sticky->edit);
        std::wstring text(length + 1, L'\0');
        GetWindowText(sticky->edit, text.data(), length + 1);
        text.resize(length);
        sticky->owner->SendMap({{flutter::EncodableValue("type"), flutter::EncodableValue("sticky-text")},
                                {flutter::EncodableValue("note"), flutter::EncodableValue(sticky->id)},
                                {flutter::EncodableValue("text"), flutter::EncodableValue(Narrow(FromCrlf(text)))}});
      }
      return 0;
    case WM_EXITSIZEMOVE: {
      if (sticky->anim == StickyAnim::lift || sticky->alpha < 255) StartStickyAnim(hwnd, sticky, StickyAnim::drop, 255);
      RECT window;
      GetWindowRect(hwnd, &window);
      sticky->owner->SendMap({{flutter::EncodableValue("type"), flutter::EncodableValue("sticky-bounds")},
                              {flutter::EncodableValue("note"), flutter::EncodableValue(sticky->id)},
                              {flutter::EncodableValue("x"), flutter::EncodableValue(Dip(window.left))},
                              {flutter::EncodableValue("y"), flutter::EncodableValue(Dip(window.top))},
                              {flutter::EncodableValue("width"), flutter::EncodableValue(Dip(window.right - window.left))},
                              {flutter::EncodableValue("height"), flutter::EncodableValue(Dip(window.bottom - window.top))}});
      return 0;
    }
    case WM_NCDESTROY:
      SetWindowLongPtr(hwnd, GWLP_USERDATA, 0);
      delete sticky;
      return DefWindowProc(hwnd, message, wparam, lparam);
  }
  return DefWindowProc(hwnd, message, wparam, lparam);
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

namespace {
constexpr UINT_PTR kMorphTimer = 42;
// A gentle overshoot, so the glass settles like a drop of liquid.
double EaseOutBack(double t) {
  const double c1 = 1.25, c3 = c1 + 1;
  return 1 + c3 * std::pow(t - 1, 3) + c1 * std::pow(t - 1, 2);
}
}  // namespace

void FlutterWindow::ApplyGlass(bool glass) {
  HWND hwnd = GetHandle();
  // Clear glass: Flutter paints the tint, rim and sheen, and the area outside the pill is see-through.
  // (Windows' acrylic always blurs the full rectangle, which showed square corners around the pill.)
  const DWORD backdrop = 1;  // DWMSBT_NONE
  DwmSetWindowAttribute(hwnd, 38 /* DWMWA_SYSTEMBACKDROP_TYPE */, &backdrop, sizeof(backdrop));
  const DWORD corners = glass ? 1 /* DWMWCP_DONOTROUND, the region rounds it */ : 2 /* DWMWCP_ROUND */;
  DwmSetWindowAttribute(hwnd, 33, &corners, sizeof(corners));
  glass_ = glass;
}

void FlutterWindow::ShapeWindow(int width, int height) {
  HWND hwnd = GetHandle();
  if (!glass_) { SetWindowRgn(hwnd, nullptr, TRUE); return; }
  const int radius = glass_mode_ == "compact" ? height : MulDiv(56, GetDpiForWindow(hwnd), 96);
  SetWindowRgn(hwnd, CreateRoundRectRgn(0, 0, width + 1, height + 1, radius, radius), TRUE);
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
  else if (mode == "preview") { width = 420; height = 410; }
  else if (mode == "capture") { width = 560; height = 150; }
  width = (std::min)(scale(width), static_cast<int>(area.right - area.left));
  height = (std::min)(scale(height), static_cast<int>(area.bottom - area.top));
  const int x = area.left + (area.right - area.left - width) / 2;
  const int y = area.top + (std::min)(scale(offset_y), static_cast<int>(area.bottom - area.top - height));
  const bool glass = mode == "compact" || mode == "preview";
  const bool morph = glass && glass_ && IsWindowVisible(hwnd) && mode != glass_mode_;
  glass_mode_ = mode;
  KillTimer(hwnd, kMorphTimer);
  if (morph) {
    // Pill <-> card: grow or shrink smoothly from where the window is now.
    GetWindowRect(hwnd, &morph_from_);
    morph_to_ = RECT{x, y, x + width, y + height};
    morph_started_ = GetTickCount64();
    SetWindowPos(hwnd, topmost_ ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    SetTimer(hwnd, kMorphTimer, 8, nullptr);
    return;
  }
  ApplyGlass(glass);
  SetWindowPos(hwnd, topmost_ ? HWND_TOPMOST : HWND_NOTOPMOST, x, y, width, height,
               SWP_SHOWWINDOW | SWP_FRAMECHANGED);
  ShapeWindow(width, height);
  if (mode == "expanded" || mode == "capture") {
    SetForegroundWindow(hwnd);
    if (flutter_controller_) SetFocus(flutter_controller_->view()->GetNativeWindow());
  }
}

void FlutterWindow::MorphStep() {
  HWND hwnd = GetHandle();
  const double t = (std::min)(1.0, (GetTickCount64() - morph_started_) / 340.0);
  const double e = EaseOutBack(t);
  const auto mix = [e](LONG a, LONG b) { return static_cast<int>(a + (b - a) * e); };
  // Keep it centred and pinned to the top while the size changes.
  const int width = mix(morph_from_.right - morph_from_.left, morph_to_.right - morph_to_.left);
  const int height = (std::max)(8, mix(morph_from_.bottom - morph_from_.top, morph_to_.bottom - morph_to_.top));
  const int centre = (morph_to_.left + morph_to_.right) / 2;
  SetWindowPos(hwnd, nullptr, centre - width / 2, morph_to_.top, width, height,
               SWP_NOZORDER | SWP_NOACTIVATE);
  ShapeWindow(width, height);
  if (t >= 1) KillTimer(hwnd, kMorphTimer);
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
  // Let the acrylic backdrop show through wherever Flutter paints transparent (the glass island).
  const MARGINS sheet{-1, -1, -1, -1};
  DwmExtendFrameIntoClientArea(hwnd, &sheet);
  const BOOL dark = TRUE;
  DwmSetWindowAttribute(hwnd, 20 /* DWMWA_USE_IMMERSIVE_DARK_MODE */, &dark, sizeof(dark));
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
    } else if (method == "stickyOpen") {
      const std::string id = Arg<std::string>(args, "id").value_or("");
      if (id.empty()) { result->Error("sticky", "Missing note."); return; }
      OpenSticky(id, Wide(Arg<std::string>(args, "title").value_or("")), Wide(Arg<std::string>(args, "body").value_or("")),
                 static_cast<int>(IntArg(args, "x", 200)), static_cast<int>(IntArg(args, "y", 160)),
                 static_cast<int>(IntArg(args, "width", 260)), static_cast<int>(IntArg(args, "height", 240)));
      result->Success();
    } else if (method == "stickyClose") {
      CloseSticky(Arg<std::string>(args, "id").value_or(""));
      result->Success();
    } else if (method == "foregroundApp") {
      // The app you were working in before pointing at the island.
      flutter::EncodableMap app;
      if (last_app_ && IsWindow(last_app_)) {
        DWORD pid = 0;
        GetWindowThreadProcessId(last_app_, &pid);
        std::wstring path(MAX_PATH, L'\0');
        DWORD size = MAX_PATH;
        if (HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid)) {
          if (QueryFullProcessImageName(process, 0, path.data(), &size)) path.resize(size); else path.clear();
          CloseHandle(process);
        } else {
          path.clear();
        }
        const int length = GetWindowTextLength(last_app_);
        std::wstring title(length + 1, L'\0');
        GetWindowText(last_app_, title.data(), length + 1);
        title.resize(length);
        app[flutter::EncodableValue("path")] = flutter::EncodableValue(Narrow(path));
        app[flutter::EncodableValue("title")] = flutter::EncodableValue(Narrow(title));
      }
      result->Success(flutter::EncodableValue(app));
    } else if (method == "activateApp") {
      if (last_app_ && IsWindow(last_app_)) {
        if (IsIconic(last_app_)) ShowWindow(last_app_, SW_RESTORE);
        SetForegroundWindow(last_app_);
      }
      result->Success();
    } else if (method == "quit") {
      quitting_ = true;
      result->Success();
      PostMessage(GetHandle(), WM_CLOSE, 0, 0);
    } else {
      result->NotImplemented();
    }
  });
  AddTray();
  // Remember the last app window you used (not the island or a sticky), for "Working in".
  self_ = this;
  foreground_hook_ = SetWinEventHook(EVENT_SYSTEM_FOREGROUND, EVENT_SYSTEM_FOREGROUND, nullptr,
      [](HWINEVENTHOOK, DWORD, HWND hwnd, LONG, LONG, DWORD, DWORD) {
        DWORD pid = 0;
        GetWindowThreadProcessId(hwnd, &pid);
        if (self_ && hwnd && pid != GetCurrentProcessId() && GetWindowTextLength(hwnd) > 0) self_->last_app_ = hwnd;
      }, 0, 0, WINEVENT_OUTOFCONTEXT);

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });
  flutter_controller_->ForceRedraw();
  return true;
}

FlutterWindow* FlutterWindow::self_ = nullptr;

void FlutterWindow::OnDestroy() {
  if (foreground_hook_) UnhookWinEvent(foreground_hook_);
  self_ = nullptr;
  while (!stickies_.empty()) CloseSticky(stickies_.begin()->first, false);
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
    case WM_TIMER:
      if (wparam == kMorphTimer) { MorphStep(); return 0; }
      break;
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
