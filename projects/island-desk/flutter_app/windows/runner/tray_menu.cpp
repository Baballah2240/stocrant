#include "tray_menu.h"

#include <dwmapi.h>
#include <objidl.h>
#include <windowsx.h>

#include <algorithm>

// GDI+ expects min/max in its own namespace, and its headers trip warnings-as-errors.
namespace Gdiplus { using std::max; using std::min; }
#pragma warning(push)
#pragma warning(disable : 4458)
#include <gdiplus.h>
#pragma warning(pop)

namespace {
constexpr int kWidth = 264, kPad = 7, kHeader = 34, kRow = 36, kLine = 11;
constexpr UINT_PTR kFade = 1, kWatch = 2;
constexpr COLORREF kInk = RGB(245, 247, 255), kMuted = RGB(155, 163, 183), kGreen = RGB(134, 239, 172);

struct Menu {
  HWND owner;
  std::vector<TrayMenuItem> items;
  std::function<void(int)> pick;
  int selected = -1;
  bool closing = false;
  POINT opened_at{};
  int rest_y = 0;
  ULONGLONG started = 0;
  UINT dpi = 96;
  HFONT text = nullptr, bold = nullptr, icons = nullptr;
  int Px(int value) const { return MulDiv(value, dpi, 96); }
};
HWND open_menu = nullptr;

RECT RowRect(const Menu& menu, int index) {
  int y = kPad + kHeader;
  for (int i = 0; i < index; i++) y += menu.items[i].id ? kRow : kLine;
  return {menu.Px(kPad), menu.Px(y), menu.Px(kWidth - kPad), menu.Px(y + (menu.items[index].id ? kRow : kLine))};
}
int RowAt(const Menu& menu, POINT point) {
  for (int i = 0; i < static_cast<int>(menu.items.size()); i++) {
    const RECT row = RowRect(menu, i);
    if (menu.items[i].id && PtInRect(&row, point)) return i;
  }
  return -1;
}
void Select(HWND hwnd, Menu* menu, int index) {
  if (index == menu->selected) return;
  menu->selected = index;
  InvalidateRect(hwnd, nullptr, FALSE);
}
// Next usable row in a direction, skipping dividers and wrapping round.
void Step(HWND hwnd, Menu* menu, int from, int direction) {
  const int count = static_cast<int>(menu->items.size());
  int i = from;
  do { i = (i + direction + count) % count; } while (!menu->items[i].id);
  Select(hwnd, menu, i);
}
void Finish(HWND hwnd, Menu* menu, int index) {
  if (menu->closing) return;
  menu->closing = true;
  const int id = index >= 0 ? menu->items[index].id : 0;
  const auto pick = menu->pick;
  // Keep the foreground in this app, so the window the command opens may take the keyboard.
  if (id && GetForegroundWindow() == hwnd) SetForegroundWindow(menu->owner);
  DestroyWindow(hwnd);  // frees menu
  if (id) pick(id);
}

void RoundPath(Gdiplus::GraphicsPath* path, Gdiplus::RectF r, float radius) {
  const float d = radius * 2;
  path->AddArc(r.X, r.Y, d, d, 180, 90);
  path->AddArc(r.GetRight() - d, r.Y, d, d, 270, 90);
  path->AddArc(r.GetRight() - d, r.GetBottom() - d, d, d, 0, 90);
  path->AddArc(r.X, r.GetBottom() - d, d, d, 90, 90);
  path->CloseFigure();
}

void Paint(HDC dc, const RECT& client, const Menu& menu) {
  using namespace Gdiplus;
  const REAL w = static_cast<REAL>(client.right), h = static_cast<REAL>(client.bottom);
  {
    Graphics g(dc);
    // Navy to teal, with the purple-to-green edge of the hover card.
    LinearGradientBrush back(PointF(-1, 0), PointF(w + 1, h), Color(17, 21, 40), Color(36, 72, 63));
    const Color colors[] = {Color(17, 21, 40), Color(31, 41, 75), Color(36, 72, 63)};
    const REAL stops[] = {0.f, .55f, 1.f};
    back.SetInterpolationColors(colors, stops, 3);
    g.FillRectangle(&back, 0.f, 0.f, w, h);
    g.SetSmoothingMode(SmoothingModeAntiAlias);
    LinearGradientBrush edge(PointF(-1, 0), PointF(w + 1, 0), Color(139, 124, 246), Color(134, 239, 172));
    Pen rim(&edge, static_cast<REAL>(menu.dpi) / 96.f * 1.4f);
    GraphicsPath outline;
    RoundPath(&outline, RectF(.5f, .5f, w - 1.5f, h - 1.5f), static_cast<REAL>(menu.Px(8)));
    g.DrawPath(&rim, &outline);
    SolidBrush green(Color(134, 239, 172));
    const int dot = menu.Px(7);
    g.FillEllipse(&green, menu.Px(kPad + 13), menu.Px(kPad) + (menu.Px(kHeader) - dot) / 2, dot, dot);
    for (int i = 0; i < static_cast<int>(menu.items.size()); i++) {
      const RECT r = RowRect(menu, i);
      if (!menu.items[i].id) {
        SolidBrush line(Color(31, 255, 255, 255));
        g.FillRectangle(&line, static_cast<int>(r.left) + menu.Px(8), static_cast<int>(r.top + r.bottom) / 2, static_cast<int>(r.right - r.left) - menu.Px(16), 1);
      } else if (i == menu.selected) {
        GraphicsPath pill;
        const REAL height = static_cast<REAL>(r.bottom - r.top - menu.Px(2));
        RoundPath(&pill, RectF(static_cast<REAL>(r.left), static_cast<REAL>(r.top + menu.Px(1)), static_cast<REAL>(r.right - r.left - 1), height), height / 2 - .5f);
        SolidBrush fill(Color(44, 85, 73));
        Pen ring(Color(179, 134, 239, 172), 1);
        g.FillPath(&fill, &pill);
        g.DrawPath(&ring, &pill);
      }
    }
  }
  SetBkMode(dc, TRANSPARENT);
  const auto write = [&](HFONT font, COLORREF color, const std::wstring& text, RECT r, UINT flags) {
    SelectObject(dc, font);
    SetTextColor(dc, color);
    DrawText(dc, text.c_str(), -1, &r, DT_SINGLELINE | DT_VCENTER | DT_NOPREFIX | flags);
  };
  const HGDIOBJ before = GetCurrentObject(dc, OBJ_FONT);
  write(menu.bold, kInk, L"Island Desk", {menu.Px(kPad + 28), menu.Px(kPad), client.right, menu.Px(kPad + kHeader)}, DT_LEFT);
  for (int i = 0; i < static_cast<int>(menu.items.size()); i++) {
    const TrayMenuItem& item = menu.items[i];
    if (!item.id) continue;
    const RECT r = RowRect(menu, i);
    const bool on = i == menu.selected;
    write(menu.icons, on || item.checked ? kGreen : kInk, item.icon, {r.left + menu.Px(8), r.top, r.left + menu.Px(32), r.bottom}, DT_CENTER);
    write(menu.text, on ? kGreen : kInk, item.label, {r.left + menu.Px(40), r.top, r.right, r.bottom}, DT_LEFT);
    const RECT end{r.left, r.top, r.right - menu.Px(14), r.bottom};
    if (item.checked) write(menu.icons, kGreen, L"\uE73E", end, DT_RIGHT);
    else if (!item.shortcut.empty()) write(menu.text, kMuted, item.shortcut, end, DT_RIGHT);
  }
  SelectObject(dc, before);
}

LRESULT CALLBACK MenuProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
  auto* menu = reinterpret_cast<Menu*>(GetWindowLongPtr(hwnd, GWLP_USERDATA));
  if (!menu) return DefWindowProc(hwnd, message, wparam, lparam);
  switch (message) {
    case WM_ERASEBKGND:
      return 1;
    case WM_PAINT: {
      PAINTSTRUCT paint;
      RECT client;
      GetClientRect(hwnd, &client);
      HDC window_dc = BeginPaint(hwnd, &paint);
      HDC dc = CreateCompatibleDC(window_dc);
      HBITMAP bitmap = CreateCompatibleBitmap(window_dc, client.right, client.bottom);
      HGDIOBJ old = SelectObject(dc, bitmap);
      Paint(dc, client, *menu);
      BitBlt(window_dc, 0, 0, client.right, client.bottom, dc, 0, 0, SRCCOPY);
      SelectObject(dc, old);
      DeleteObject(bitmap);
      DeleteDC(dc);
      EndPaint(hwnd, &paint);
      return 0;
    }
    case WM_TIMER: {
      if (wparam == kFade) {  // fade in and rise a little
        const double t = std::min(1.0, (GetTickCount64() - menu->started) / 140.0);
        const double e = 1 - (1 - t) * (1 - t) * (1 - t);
        RECT window;
        GetWindowRect(hwnd, &window);
        SetLayeredWindowAttributes(hwnd, 0, static_cast<BYTE>(255 * e), LWA_ALPHA);
        SetWindowPos(hwnd, nullptr, window.left, menu->rest_y + static_cast<int>(menu->Px(8) * (1 - e)), 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
        if (t >= 1) KillTimer(hwnd, kFade);
      } else if (GetForegroundWindow() != hwnd && ((GetAsyncKeyState(VK_LBUTTON) | GetAsyncKeyState(VK_RBUTTON)) & 0x8000)) {
        // Windows may refuse to make the menu active; a click elsewhere must still close it.
        POINT point;
        RECT window;
        GetCursorPos(&point);
        GetWindowRect(hwnd, &window);
        if (!PtInRect(&window, point)) Finish(hwnd, menu, -1);
      }
      return 0;
    }
    case WM_ACTIVATE:
      if (LOWORD(wparam) == WA_INACTIVE) Finish(hwnd, menu, -1);
      return 0;
    case WM_MOUSEMOVE: {
      POINT point{GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)}, screen = point;
      ClientToScreen(hwnd, &screen);
      // Opening under a resting pointer must not choose a row by itself.
      if (screen.x == menu->opened_at.x && screen.y == menu->opened_at.y) return 0;
      menu->opened_at = {LONG_MIN, LONG_MIN};
      Select(hwnd, menu, RowAt(*menu, point));
      TRACKMOUSEEVENT track{sizeof(track), TME_LEAVE, hwnd, 0};
      TrackMouseEvent(&track);
      return 0;
    }
    case WM_MOUSELEAVE:
      Select(hwnd, menu, -1);
      return 0;
    case WM_LBUTTONUP:
    case WM_RBUTTONUP: {
      const int row = RowAt(*menu, {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)});
      if (row >= 0) Finish(hwnd, menu, row);
      return 0;
    }
    case WM_KEYDOWN:
      switch (wparam) {
        case VK_ESCAPE: Finish(hwnd, menu, -1); break;
        case VK_DOWN: Step(hwnd, menu, menu->selected, 1); break;
        case VK_UP: Step(hwnd, menu, menu->selected < 0 ? 0 : menu->selected, -1); break;
        case VK_HOME: Step(hwnd, menu, -1, 1); break;
        case VK_END: Step(hwnd, menu, 0, -1); break;
        case VK_RETURN:
        case VK_SPACE:
          if (menu->selected >= 0) Finish(hwnd, menu, menu->selected);
          break;
      }
      return 0;
    case WM_NCDESTROY:
      SetWindowLongPtr(hwnd, GWLP_USERDATA, 0);
      if (open_menu == hwnd) open_menu = nullptr;
      DeleteObject(menu->text);
      DeleteObject(menu->bold);
      DeleteObject(menu->icons);
      delete menu;
      break;
  }
  return DefWindowProc(hwnd, message, wparam, lparam);
}
}  // namespace

void ShowIslandMenu(HWND owner, std::vector<TrayMenuItem> items, std::function<void(int)> pick) {
  if (open_menu) DestroyWindow(open_menu);
  static bool registered = false;
  if (!registered) {
    WNDCLASS wc{};
    wc.style = CS_DROPSHADOW;
    wc.lpfnWndProc = MenuProc;
    wc.hInstance = GetModuleHandle(nullptr);
    wc.lpszClassName = L"IslandDeskMenu";
    wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
    RegisterClass(&wc);
    Gdiplus::GdiplusStartupInput startup;
    static ULONG_PTR token;  // kept for the life of the app
    Gdiplus::GdiplusStartup(&token, &startup, nullptr);
    registered = true;
  }
  POINT point;
  GetCursorPos(&point);
  // Created at the pointer, so it has that monitor's scale.
  HWND hwnd = CreateWindowEx(WS_EX_TOOLWINDOW | WS_EX_TOPMOST | WS_EX_LAYERED, L"IslandDeskMenu", L"Island Desk menu", WS_POPUP,
                             point.x, point.y, 1, 1, nullptr, nullptr, GetModuleHandle(nullptr), nullptr);
  if (!hwnd) return;
  auto* menu = new Menu{owner, std::move(items), std::move(pick)};
  menu->opened_at = point;
  menu->dpi = GetDpiForWindow(hwnd);
  const auto font = [&](int points, int weight, const wchar_t* face) {
    return CreateFont(-MulDiv(points, menu->dpi, 72), 0, 0, 0, weight, 0, 0, 0, DEFAULT_CHARSET, 0, 0, CLEARTYPE_QUALITY, 0, face);
  };
  menu->text = font(9, FW_NORMAL, L"Segoe UI");
  menu->bold = font(9, FW_BOLD, L"Segoe UI Semibold");
  menu->icons = font(10, FW_NORMAL, L"Segoe MDL2 Assets");
  open_menu = hwnd;
  SetWindowLongPtr(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(menu));
  const DWORD round = 2 /* DWMWCP_ROUND */, no_border = 0xFFFFFFFE /* DWMWA_COLOR_NONE */;
  DwmSetWindowAttribute(hwnd, 33, &round, sizeof(round));
  DwmSetWindowAttribute(hwnd, 34, &no_border, sizeof(no_border));

  const int width = menu->Px(kWidth);
  const int height = RowRect(*menu, static_cast<int>(menu->items.size()) - 1).bottom + menu->Px(kPad);
  MONITORINFO info{sizeof(info)};
  GetMonitorInfo(MonitorFromPoint(point, MONITOR_DEFAULTTONEAREST), &info);
  const RECT area = info.rcWork;
  // Like a normal menu: beside the pointer, flipped when there is no room, never over the taskbar.
  int x = point.x + width > area.right ? point.x - width : point.x;
  int y = point.y + height > area.bottom ? point.y - height : point.y;
  x = std::max(static_cast<int>(area.left), std::min(x, static_cast<int>(area.right) - width));
  y = std::max(static_cast<int>(area.top), std::min(y, static_cast<int>(area.bottom) - height));
  menu->rest_y = y;
  menu->started = GetTickCount64();
  BOOL animate = TRUE;
  SystemParametersInfo(SPI_GETCLIENTAREAANIMATION, 0, &animate, 0);
  SetLayeredWindowAttributes(hwnd, 0, animate ? 0 : 255, LWA_ALPHA);
  SetWindowPos(hwnd, HWND_TOPMOST, x, animate ? y + menu->Px(8) : y, width, height, SWP_NOACTIVATE);
  if (animate) SetTimer(hwnd, kFade, 10, nullptr);
  SetTimer(hwnd, kWatch, 50, nullptr);
  ShowWindow(hwnd, SW_SHOWNOACTIVATE);
  SetForegroundWindow(hwnd);
}
