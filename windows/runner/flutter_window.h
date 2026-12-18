#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
inline constexpr wchar_t kActivateInstanceMessageName[] =
    L"LiTang_ActivateInstance_8E9A7A4C";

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

  // Native window control channel ("litang/window").
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;

  // System tray support.
  void AddTrayIcon(HWND hwnd);
  void RemoveTrayIcon();
  void RestoreFromTray(HWND hwnd);
  void ShowTrayMenu(HWND hwnd);

  bool minimize_to_tray_ = false;
  bool tray_icon_added_ = false;
  bool force_quit_ = false;
  UINT taskbar_created_msg_ = 0;
  UINT activate_instance_msg_ = 0;
  HICON tray_icon_ = nullptr;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
