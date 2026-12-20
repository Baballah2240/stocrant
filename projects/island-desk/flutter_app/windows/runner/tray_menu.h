#ifndef RUNNER_TRAY_MENU_H_
#define RUNNER_TRAY_MENU_H_

#include <windows.h>

#include <functional>
#include <string>
#include <vector>

struct TrayMenuItem {
  int id = 0;  // 0 draws a dividing line
  std::wstring icon;  // Segoe MDL2 Assets
  std::wstring label;
  std::wstring shortcut;
  bool checked = false;
};

// The tray menu in the island's style. Opens at the pointer; `pick` runs with the chosen id.
void ShowIslandMenu(HWND owner, std::vector<TrayMenuItem> items, std::function<void(int)> pick);

#endif  // RUNNER_TRAY_MENU_H_
