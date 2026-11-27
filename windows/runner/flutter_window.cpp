#include "flutter_window.h"

#include <shellapi.h>

#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"

namespace {

std::wstring Utf16FromUtf8(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  int len = ::MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                  static_cast<int>(utf8.size()), nullptr, 0);
  if (len <= 0) return std::wstring();
  std::wstring out(static_cast<size_t>(len), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                        static_cast<int>(utf8.size()), out.data(), len);
  return out;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "litang/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HWND hwnd = GetHandle();
        const std::string& method = call.method_name();
        if (hwnd == nullptr) {
          if (method == "isMaximized" || method == "isFocused") {
            result->Success(flutter::EncodableValue(false));
          } else if (method == "launchElevated") {
            result->Error("WINDOW_CLOSED", "Window handle is unavailable");
          } else {
            result->Success();
          }
          return;
        }
        if (method == "startDrag") {
          result->Success();
          ::ReleaseCapture();
          ::PostMessage(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
        } else if (method == "minimize") {
          ::ShowWindow(hwnd, SW_MINIMIZE);
          result->Success();
        } else if (method == "toggleMaximize") {
          ::ShowWindow(hwnd, ::IsZoomed(hwnd) ? SW_RESTORE : SW_MAXIMIZE);
          result->Success();
        } else if (method == "close") {
          ::PostMessage(hwnd, WM_CLOSE, 0, 0);
          result->Success();
        } else if (method == "saveWindowState") {
          SaveWindowState();
          result->Success();
        } else if (method == "setTheme") {
          const auto* dark = std::get_if<bool>(call.arguments());
          if (dark != nullptr) {
            SetDarkMode(*dark);
          }
          result->Success();
        } else if (method == "bringToFront") {
          BringToFront();
          result->Success();
        } else if (method == "isMaximized") {
          result->Success(flutter::EncodableValue(::IsZoomed(hwnd) != FALSE));
        } else if (method == "isFocused") {
          result->Success(
              flutter::EncodableValue(::GetForegroundWindow() == hwnd));
        } else if (method == "showSystemMenu") {
          POINT cursor{};
          ::GetCursorPos(&cursor);
          HMENU menu = ::GetSystemMenu(hwnd, FALSE);
          if (menu != nullptr) {
            bool zoomed = ::IsZoomed(hwnd) != FALSE;
            ::EnableMenuItem(
                menu, SC_RESTORE,
                MF_BYCOMMAND | (zoomed ? MF_ENABLED : MF_GRAYED));
            ::EnableMenuItem(
                menu, SC_MAXIMIZE,
                MF_BYCOMMAND | (zoomed ? MF_GRAYED : MF_ENABLED));
            ::EnableMenuItem(
                menu, SC_MOVE,
                MF_BYCOMMAND | (zoomed ? MF_GRAYED : MF_ENABLED));
            ::EnableMenuItem(
                menu, SC_SIZE,
                MF_BYCOMMAND | (zoomed ? MF_GRAYED : MF_ENABLED));
            ::SetForegroundWindow(hwnd);
            UINT cmd = ::TrackPopupMenu(
                menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, cursor.x, cursor.y, 0,
                hwnd, nullptr);
            if (cmd != 0) {
              ::PostMessage(hwnd, WM_SYSCOMMAND, cmd, 0);
            }
            ::PostMessage(hwnd, WM_NULL, 0, 0);
          }
          result->Success();
        } else if (method == "launchElevated") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (args == nullptr) {
            result->Error("INVALID_ARGS", "Expected map arguments");
            return;
          }
          auto path_it = args->find(flutter::EncodableValue("path"));
          auto params_it = args->find(flutter::EncodableValue("args"));
          const auto* path_str = path_it != args->end()
                                     ? std::get_if<std::string>(&path_it->second)
                                     : nullptr;
          const auto* params_str =
              params_it != args->end()
                  ? std::get_if<std::string>(&params_it->second)
                  : nullptr;
          if (path_str == nullptr || path_str->empty()) {
            result->Error("INVALID_ARGS", "Missing executable path");
            return;
          }
          std::wstring wpath = Utf16FromUtf8(*path_str);
          if (wpath.empty()) {
            result->Error("INVALID_ARGS", "Invalid executable path");
            return;
          }
          std::wstring wparams =
              params_str != nullptr ? Utf16FromUtf8(*params_str) : L"";
          SHELLEXECUTEINFOW sei{};
          sei.cbSize = sizeof(sei);
          sei.fMask = SEE_MASK_NOASYNC;
          sei.hwnd = hwnd;
          sei.lpVerb = L"runas";
          sei.lpFile = wpath.c_str();
          sei.lpParameters = wparams.empty() ? nullptr : wparams.c_str();
          sei.nShow = SW_SHOWNORMAL;
          if (::ShellExecuteExW(&sei)) {
            result->Success(flutter::EncodableValue("ok"));
          } else if (::GetLastError() == ERROR_CANCELLED) {
            result->Success(flutter::EncodableValue("cancelled"));
          } else {
            result->Error("LAUNCH_FAILED",
                          "Failed to launch elevated installer");
          }
        } else {
          result->NotImplemented();
        }
      });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  window_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_ACTIVATE:
      if (window_channel_) {
        bool active = LOWORD(wparam) != WA_INACTIVE;
        window_channel_->InvokeMethod(
            "windowFocusChanged",
            std::make_unique<flutter::EncodableValue>(active));
      }
      break;
    case WM_FONTCHANGE:
      if (flutter_controller_ && flutter_controller_->engine()) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
