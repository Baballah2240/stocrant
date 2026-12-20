#include "flutter_window.h"

#include <cmath>
#include <optional>
#include <algorithm>
#include <string>
#include <dwmapi.h>
#include <mmdeviceapi.h>
#include <endpointvolume.h>
#include <shellapi.h>
#include <windowsx.h>
#include <objidl.h>
// GDI+ expects min/max in its own namespace, and its headers trip warnings-as-errors.
namespace Gdiplus { using std::max; using std::min; }
#pragma warning(push)
#pragma warning(disable : 4458)
#include <gdiplus.h>
#pragma warning(pop)
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"
#include "tray_menu.h"

namespace {
// Default speakers' master volume, straight through Core Audio: instant, and mute is real mute.
IAudioEndpointVolume* DefaultSpeakerVolume() {
  IMMDeviceEnumerator* enumerator = nullptr;
  if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, __uuidof(IMMDeviceEnumerator),
                              reinterpret_cast<void**>(&enumerator)))) return nullptr;
  IMMDevice* device = nullptr;
  IAudioEndpointVolume* volume = nullptr;
  if (SUCCEEDED(enumerator->GetDefaultAudioEndpoint(eRender, eMultimedia, &device))) {
    device->Activate(__uuidof(IAudioEndpointVolume), CLSCTX_ALL, nullptr, reinterpret_cast<void**>(&volume));
    device->Release();
  }
  enumerator->Release();
  return volume;
}
}  // namespace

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
constexpr int kStickyBar = 34, kStickyEdit = 100;
// Navy notes like the hover card: the title bar runs from navy into the note's accent, which also
// colours the window edge, the dot and the pin. Names are stored in the workspace file.
struct StickyPalette { const char* name; COLORREF accent, bar_left, bar_right, paper; };
constexpr StickyPalette kStickyPalettes[] = {
    {"lilac", RGB(189, 179, 255), RGB(24, 28, 56), RGB(62, 53, 120), RGB(22, 25, 49)},
    {"mint", RGB(134, 239, 172), RGB(20, 28, 52), RGB(36, 84, 70), RGB(18, 31, 43)},
    {"peach", RGB(255, 181, 149), RGB(29, 27, 52), RGB(100, 58, 56), RGB(34, 28, 45)},
    {"sky", RGB(124, 196, 255), RGB(20, 28, 56), RGB(30, 76, 120), RGB(18, 31, 54)},
    {"lemon", RGB(245, 217, 122), RGB(27, 29, 50), RGB(92, 79, 38), RGB(33, 32, 41)},
};
constexpr COLORREF kStickyInk = RGB(245, 247, 255), kStickyButton = RGB(32, 34, 44);
constexpr int kStickyPaletteCount = 5;
int PaletteIndex(const std::string& name) {
  for (int i = 0; i < kStickyPaletteCount; i++) if (name == kStickyPalettes[i].name) return i;
  return 0;
}
constexpr UINT_PTR kStickyTimer = 7;
// Motion: open = fade in and rise, close = fade out and sink, drag = slight see-through lift.
enum class StickyAnim { none, open, close, lift, drop };
struct Sticky {
  FlutterWindow* owner;
  std::string id;
  std::wstring title;
  HWND edit = nullptr;
  bool updating = false;
  int hover = -1;  // title-bar button under the pointer: 0 close, 1 pin, 2 colour
  int palette = 0;
  bool on_top = true;
  HBRUSH paper_brush = nullptr;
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
Gdiplus::Color Plus(COLORREF c, BYTE alpha = 255) { return {alpha, GetRValue(c), GetGValue(c), GetBValue(c)}; }
void StickyBorder(HWND hwnd, int palette) {
  // Windows 11 draws the edge, so it follows the rounded corners; Windows 10 ignores this.
  const COLORREF accent = kStickyPalettes[palette].accent;
  DwmSetWindowAttribute(hwnd, 34 /* DWMWA_BORDER_COLOR */, &accent, sizeof(accent));
}
HFONT StickyFont(bool bold) {
  static HFONT regular = nullptr, heavy = nullptr;
  HFONT& font = bold ? heavy : regular;
  if (!font) {
    const int height = -MulDiv(bold ? 10 : 12, GetDpiForSystem(), 72);
    font = CreateFont(height, 0, 0, 0, bold ? FW_BOLD : FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0,
                      CLEARTYPE_QUALITY, 0, bold ? L"Segoe UI Semibold" : L"Segoe UI");
  }
  return font;
}
HFONT StickyIcons() {
  static HFONT icons = nullptr;
  if (!icons) {
    icons = CreateFont(-MulDiv(8, GetDpiForSystem(), 72), 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0,
                       CLEARTYPE_QUALITY, 0, L"Segoe MDL2 Assets");
  }
  return icons;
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
                               int x, int y, int width, int height, const std::string& color, bool on_top) {
  const std::wstring text = ToCrlf(body);
  if (auto found = stickies_.find(id); found != stickies_.end()) {
    // Already on the desktop: refresh the text only if it changed elsewhere (avoids moving the caret).
    auto* sticky = reinterpret_cast<Sticky*>(GetWindowLongPtr(found->second, GWLP_USERDATA));
    sticky->title = title.empty() ? L"Sticky note" : title;
    if (sticky->palette != PaletteIndex(color) || sticky->on_top != on_top) {
      sticky->palette = PaletteIndex(color);
      StickyBorder(found->second, sticky->palette);
      sticky->on_top = on_top;
      SetWindowPos(found->second, on_top ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
      InvalidateRect(sticky->edit, nullptr, TRUE);
    }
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
    Gdiplus::GdiplusStartupInput startup;
    static ULONG_PTR token;  // kept for the life of the app
    Gdiplus::GdiplusStartup(&token, &startup, nullptr);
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
  auto* sticky = new Sticky{this, id, title.empty() ? L"Sticky note" : title};
  sticky->palette = PaletteIndex(color);
  sticky->on_top = on_top;
  HWND hwnd = CreateWindowEx(WS_EX_TOOLWINDOW | WS_EX_LAYERED | (on_top ? WS_EX_TOPMOST : 0), L"IslandDeskSticky", sticky->title.c_str(),
                             WS_POPUP | WS_THICKFRAME | WS_CLIPCHILDREN, rect.left, rect.top,
                             rect.right - rect.left, rect.bottom - rect.top, nullptr, nullptr,
                             GetModuleHandle(nullptr), sticky);
  if (!hwnd) { delete sticky; return; }
  const DWORD round = 2;
  DwmSetWindowAttribute(hwnd, 33, &round, sizeof(round));
  StickyBorder(hwnd, sticky->palette);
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
  // Title-bar buttons, right to left: close, pin (stay on top), colour.
  const int cell = Px(28), edge_gap = Px(5);
  const auto button = [&](int i) {
    const LONG right = client.right - edge_gap - i * cell;
    return RECT{right - cell, 0, right, bar};
  };
  const RECT buttons[3] = {button(0), button(1), button(2)};
  const auto button_at = [&](POINT point) {
    for (int i = 0; i < 3; i++) if (PtInRect(&buttons[i], point)) return i;
    return -1;
  };
  const StickyPalette& colors = kStickyPalettes[sticky->palette];
  const auto send_style = [&]() {
    sticky->owner->SendMap({{flutter::EncodableValue("type"), flutter::EncodableValue("sticky-style")},
                            {flutter::EncodableValue("note"), flutter::EncodableValue(sticky->id)},
                            {flutter::EncodableValue("color"), flutter::EncodableValue(std::string(kStickyPalettes[sticky->palette].name))},
                            {flutter::EncodableValue("onTop"), flutter::EncodableValue(sticky->on_top)}});
  };
  switch (message) {
    case WM_CREATE:
      sticky->edit = CreateWindowEx(0, L"EDIT", L"",
                                    WS_CHILD | WS_VISIBLE | ES_MULTILINE | ES_AUTOVSCROLL | ES_WANTRETURN,
                                    0, 0, 0, 0, hwnd, reinterpret_cast<HMENU>(static_cast<INT_PTR>(kStickyEdit)),
                                    GetModuleHandle(nullptr), nullptr);
      SendMessage(sticky->edit, WM_SETFONT, reinterpret_cast<WPARAM>(StickyFont(false)), TRUE);
      SendMessage(sticky->edit, EM_SETMARGINS, EC_LEFTMARGIN | EC_RIGHTMARGIN, MAKELPARAM(Px(12), Px(10)));
      return 0;
    case WM_SIZE:
      MoveWindow(sticky->edit, Px(2), bar + Px(8), LOWORD(lparam) - Px(4), HIWORD(lparam) - bar - Px(12), TRUE);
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
      if (point.y < bar) return button_at(point) >= 0 ? HTCLIENT : HTCAPTION;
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
      const int over = button_at(point);
      if (over != sticky->hover) {
        sticky->hover = over;
        RECT strip{0, 0, client.right, bar};
        InvalidateRect(hwnd, &strip, FALSE);
        TRACKMOUSEEVENT track{sizeof(track), TME_LEAVE, hwnd, 0};
        TrackMouseEvent(&track);
      }
      return 0;
    }
    case WM_MOUSELEAVE:
      if (sticky->hover >= 0) {
        sticky->hover = -1;
        RECT strip{0, 0, client.right, bar};
        InvalidateRect(hwnd, &strip, FALSE);
      }
      return 0;
    case WM_LBUTTONUP: {
      POINT point{GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      switch (button_at(point)) {
        case 0:
          sticky->owner->SendMap({{flutter::EncodableValue("type"), flutter::EncodableValue("sticky-close")},
                                  {flutter::EncodableValue("note"), flutter::EncodableValue(sticky->id)}});
          break;
        case 1:  // pin: keep above other windows, or let it sit with them
          sticky->on_top = !sticky->on_top;
          SetWindowPos(hwnd, sticky->on_top ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
          InvalidateRect(hwnd, nullptr, FALSE);
          send_style();
          break;
        case 2:  // next accent colour
          sticky->palette = (sticky->palette + 1) % kStickyPaletteCount;
          StickyBorder(hwnd, sticky->palette);
          InvalidateRect(hwnd, nullptr, FALSE);
          InvalidateRect(sticky->edit, nullptr, TRUE);
          send_style();
          break;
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
      HBRUSH body = CreateSolidBrush(colors.paper);
      FillRect(dc, &client, body);
      DeleteObject(body);
      {
        Gdiplus::Graphics g(dc);
        Gdiplus::LinearGradientBrush strip(Gdiplus::Point(-1, 0), Gdiplus::Point(client.right + 1, 0),
                                           Plus(colors.bar_left), Plus(colors.bar_right));
        g.FillRectangle(&strip, 0, 0, static_cast<int>(client.right), bar);
        Gdiplus::SolidBrush line(Plus(colors.accent, 70));
        g.FillRectangle(&line, 0, bar - 1, static_cast<int>(client.right), 1);
        g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
        // The accent dot before the title, like the hover card.
        Gdiplus::SolidBrush accent(Plus(colors.accent));
        g.FillEllipse(&accent, Px(12), (bar - Px(7)) / 2, Px(7), Px(7));
        // Round dark buttons; the pin takes the accent while the note stays on top.
        for (int i = 0; i < 3; i++) {
          const bool active = i == 1 && sticky->on_top;
          const int size = Px(24), x = (buttons[i].left + buttons[i].right - size) / 2, y = (bar - size) / 2;
          Gdiplus::SolidBrush fill(Plus(sticky->hover == i ? RGB(62, 66, 84) : kStickyButton));
          Gdiplus::Pen ring(active ? Plus(colors.accent, 190) : Gdiplus::Color(42, 255, 255, 255), 1);
          g.FillEllipse(&fill, x, y, size, size);
          if (active) {
            Gdiplus::SolidBrush tint(Plus(colors.accent, 50));
            g.FillEllipse(&tint, x, y, size, size);
          }
          g.DrawEllipse(&ring, x, y, size, size);
        }
        // The colour button shows the next accent.
        Gdiplus::SolidBrush dot(Plus(kStickyPalettes[(sticky->palette + 1) % kStickyPaletteCount].accent));
        const int size = Px(10);
        g.FillEllipse(&dot, static_cast<int>(buttons[2].left + buttons[2].right - size) / 2, (bar - size) / 2, size, size);
      }
      SetBkMode(dc, TRANSPARENT);
      SelectObject(dc, StickyIcons());
      RECT pin = buttons[1], cross = buttons[0];
      SetTextColor(dc, sticky->on_top ? colors.accent : kStickyInk);
      DrawText(dc, sticky->on_top ? L"\uE841" : L"\uE718", -1, &pin, DT_SINGLELINE | DT_VCENTER | DT_CENTER);
      SetTextColor(dc, kStickyInk);
      DrawText(dc, L"\uE8BB", -1, &cross, DT_SINGLELINE | DT_VCENTER | DT_CENTER);
      SelectObject(dc, StickyFont(true));
      RECT title{Px(26), 0, buttons[2].left - Px(4), bar};
      DrawText(dc, sticky->title.c_str(), -1, &title, DT_SINGLELINE | DT_VCENTER | DT_END_ELLIPSIS | DT_NOPREFIX);
      BitBlt(window_dc, 0, 0, client.right, client.bottom, dc, 0, 0, SRCCOPY);
      SelectObject(dc, old);
      DeleteObject(bitmap);
      DeleteDC(dc);
      EndPaint(hwnd, &paint);
      return 0;
    }
    case WM_CTLCOLOREDIT: {
      if (sticky->paper_brush) DeleteObject(sticky->paper_brush);
      sticky->paper_brush = CreateSolidBrush(colors.paper);
      SetBkColor(reinterpret_cast<HDC>(wparam), colors.paper);
      SetTextColor(reinterpret_cast<HDC>(wparam), kStickyInk);
      return reinterpret_cast<LRESULT>(sticky->paper_brush);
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
      if (sticky->paper_brush) DeleteObject(sticky->paper_brush);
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
  Copy(tray_.szTip, ARRAYSIZE(tray_.szTip), L"Island Desk \u00b7 a little room for your day");
  tray_added_ = Shell_NotifyIcon(NIM_ADD, &tray_) == TRUE;
}

void FlutterWindow::ShowTrayMenu() {
  BOOL reader = FALSE;
  SystemParametersInfo(SPI_GETSCREENREADER, 0, &reader, 0);
  if (!reader) {
    ShowIslandMenu(GetHandle(),
                   {{kOpen, L"\uE8A7", L"Open Island Desk"},
                    {kCapture, L"\uE945", L"Quick capture", L"Ctrl+Alt+Space"},
                    {kFocus, focus_running_ ? L"\uE769" : L"\uE768", focus_running_ ? L"Pause focus timer" : L"Start focus timer"},
                    {kTop, L"\uE718", L"Always on top", L"", topmost_},
                    {},
                    {kQuit, L"\uE7E8", L"Quit"}},
                   [this](int id) { Send("tray", id); });
    return;
  }
  // Screen readers read the standard Windows menu, so keep it for them.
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
// The window always has the workspace's size and is see-through. Flutter animates the island inside
// it, in step with the display, and only the part in use belongs to the window (its region), so
// clicks beside the island reach whatever is behind it.
constexpr int kWindowWidth = 1000, kWindowHeight = 720, kPillWidth = 240, kPillHeight = 36,
              kCardWidth = 540, kCaptureWidth = 560, kCardHeight = 152;
}  // namespace

void FlutterWindow::ShapeWindow(const std::string& area) {
  HWND hwnd = GetHandle();
  RECT client;
  GetClientRect(hwnd, &client);
  if (area == "expanded") { SetWindowRgn(hwnd, CreateRectRgn(0, 0, client.right, client.bottom), TRUE); return; }
  const UINT dpi = GetDpiForWindow(hwnd);
  const bool pill = area == "compact";
  // A hair larger than the shape, so Flutter's smooth edge is never cut.
  const int pad = 2, w = MulDiv(pill ? kPillWidth : area == "capture" ? kCaptureWidth : kCardWidth, dpi, 96) + 2 * pad;
  const int h = MulDiv(pill ? kPillHeight : kCardHeight, dpi, 96) + 2 * pad;
  const int left = (client.right - w) / 2, top = inset_ - pad;
  SetWindowRgn(hwnd, pill ? CreateRoundRectRgn(left, top, left + w + 1, top + h + 1, h, h)
                          : CreateRectRgn(left, top, left + w, top + h), TRUE);
}

// `area` is the larger of the old and new modes while the island is still shrinking.
double FlutterWindow::Place(const std::string& mode, const std::string& area, int offset_y) {
  HWND hwnd = GetHandle();
  if (mode_.empty()) {
    const DWORD backdrop = 1 /* DWMSBT_NONE */, corners = 1 /* DWMWCP_DONOTROUND, Flutter rounds it */;
    DwmSetWindowAttribute(hwnd, 38 /* DWMWA_SYSTEMBACKDROP_TYPE */, &backdrop, sizeof(backdrop));
    DwmSetWindowAttribute(hwnd, 33, &corners, sizeof(corners));
  }
  const HWND level = topmost_ ? HWND_TOPMOST : HWND_NOTOPMOST;
  if (mode != area && !mode_.empty()) {
    SetWindowPos(hwnd, level, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
  } else {
    // The island follows the monitor the pointer is on, like the desktop version.
    POINT cursor;
    GetCursorPos(&cursor);
    MONITORINFO info{sizeof(info)};
    GetMonitorInfo(MonitorFromPoint(cursor, MONITOR_DEFAULTTOPRIMARY), &info);
    const RECT work = info.rcWork;
    // Moving to a monitor with another scale changes the sizes, so then place it once more.
    for (int pass = 0; pass < 2; pass++) {
      const UINT dpi = GetDpiForWindow(hwnd);
      const int width = (std::min)(MulDiv(kWindowWidth, dpi, 96), static_cast<int>(work.right - work.left));
      const int height = (std::min)(MulDiv(kWindowHeight, dpi, 96), static_cast<int>(work.bottom - work.top));
      const int wanted = MulDiv(offset_y, dpi, 96);
      const int top = (std::min)(wanted, static_cast<int>(work.bottom - work.top) - height);
      // Where the workspace would not fit that low, the window sits higher and the island lower in it.
      inset_ = (std::max)(0, (std::min)(wanted - top, height - MulDiv(kCardHeight, dpi, 96)));
      SetWindowPos(hwnd, level, work.left + (work.right - work.left - width) / 2, work.top + top, width, height,
                   SWP_NOACTIVATE | SWP_SHOWWINDOW | (mode_.empty() ? SWP_FRAMECHANGED : 0));
      if (GetDpiForWindow(hwnd) == dpi) break;
    }
  }
  ShapeWindow(area);
  const bool takes_keyboard = mode != mode_ && (mode == "expanded" || mode == "capture");
  mode_ = mode;
  if (takes_keyboard) {
    SetForegroundWindow(hwnd);
    if (flutter_controller_) SetFocus(flutter_controller_->view()->GetNativeWindow());
  }
  return inset_ * 96.0 / GetDpiForWindow(hwnd);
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
  // Let the desktop show through wherever Flutter paints nothing.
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
      const double inset = Place(mode, Arg<std::string>(args, "area").value_or(mode), static_cast<int>(IntArg(args, "offsetY", 5)));
      result->Success(flutter::EncodableValue(inset));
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
                 static_cast<int>(IntArg(args, "width", 260)), static_cast<int>(IntArg(args, "height", 240)),
                 Arg<std::string>(args, "color").value_or("lilac"), Arg<bool>(args, "onTop").value_or(true));
      result->Success();
    } else if (method == "stickyClose") {
      CloseSticky(Arg<std::string>(args, "id").value_or(""));
      result->Success();
    } else if (method == "volume") {
      IAudioEndpointVolume* volume = DefaultSpeakerVolume();
      if (!volume) { result->Error("volume", "No speakers found."); return; }
      const int64_t level = IntArg(args, "level", -1);
      if (level >= 0) volume->SetMasterVolumeLevelScalar(static_cast<float>(std::min<int64_t>(level, 100)) / 100.f, nullptr);
      if (const auto mute = Arg<bool>(args, "mute")) volume->SetMute(*mute ? TRUE : FALSE, nullptr);
      else if (level > 0) volume->SetMute(FALSE, nullptr);
      float scalar = 0;
      BOOL muted = FALSE;
      volume->GetMasterVolumeLevelScalar(&scalar);
      volume->GetMute(&muted);
      volume->Release();
      flutter::EncodableMap state;
      state[flutter::EncodableValue("level")] = flutter::EncodableValue(static_cast<int>(std::lround(scalar * 100)));
      state[flutter::EncodableValue("muted")] = flutter::EncodableValue(muted == TRUE);
      result->Success(flutter::EncodableValue(state));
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
