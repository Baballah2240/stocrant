#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>

#include <map>
#include <memory>
#include <string>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> platform_channel_;

  // Island desktop integration: tray icon, global shortcuts, notifications.
  NOTIFYICONDATA tray_{};
  bool tray_added_ = false;
  bool topmost_ = true;
  bool quitting_ = false;
  bool focus_running_ = false;
  void Send(const std::string& type, int64_t id = 0);
  void SendMap(flutter::EncodableMap event);

  // Sticky notes: plain native windows, one per note placed on the desktop.
  std::map<std::string, HWND> stickies_;
  void OpenSticky(const std::string& id, const std::wstring& title, const std::wstring& body,
                  int x, int y, int width, int height, const std::string& color, bool on_top);
  void CloseSticky(const std::string& id, bool animate = true);
  static LRESULT CALLBACK StickyProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam);
  void AddTray();
  void ShowTrayMenu();
  // One see-through window for every size of the island; returns the island's distance from its top.
  double Place(const std::string& mode, const std::string& area, int offset_y);
  void ShapeWindow(const std::string& area);
  std::string mode_;
  int inset_ = 0;
  // The app in use before the island was hovered.
  HWND last_app_ = nullptr;
  HWINEVENTHOOK foreground_hook_ = nullptr;
  static FlutterWindow* self_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
