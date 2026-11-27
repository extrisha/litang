#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter_windows.h>
#include <windows.h>

#include <algorithm>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  HANDLE instance_mutex = ::CreateMutexW(
      nullptr, TRUE, L"Local\\LiTang_SingleInstance_8E9A7A4C");
  if (instance_mutex != nullptr &&
      ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"\u7406\u5802");
    if (existing != nullptr) {
      if (::IsIconic(existing)) {
        ::ShowWindow(existing, SW_RESTORE);
      }
      ::SetForegroundWindow(existing);
    }
    ::CloseHandle(instance_mutex);
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  RECT saved_rect{};
  bool saved_maximized = false;
  bool created = false;
  if (Win32Window::LoadSavedWindowState(&saved_rect, &saved_maximized)) {
    window.SetStartMaximized(saved_maximized);
    created = window.CreatePhysical(L"\u7406\u5802", saved_rect);
  } else {
    Win32Window::Size size(960, 680);
    Win32Window::Point origin(80, 60);
    RECT work_area;
    if (::SystemParametersInfo(SPI_GETWORKAREA, 0, &work_area, 0)) {
      const POINT pt = {work_area.left, work_area.top};
      HMONITOR monitor = ::MonitorFromPoint(pt, MONITOR_DEFAULTTOPRIMARY);
      UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
      double scale = dpi > 0 ? dpi / 96.0 : 1.0;
      int logical_w =
          static_cast<int>((work_area.right - work_area.left) / scale);
      int logical_h =
          static_cast<int>((work_area.bottom - work_area.top) / scale);
      int target_w =
          (std::min)(960, (std::max)(520, logical_w - 32));
      int target_h =
          (std::min)(680, (std::max)(600, logical_h - 32));
      if (logical_w > 0) target_w = (std::min)(target_w, logical_w);
      if (logical_h > 0) target_h = (std::min)(target_h, logical_h);
      int work_w = work_area.right - work_area.left;
      int work_h = work_area.bottom - work_area.top;
      int phys_w = (std::min)(static_cast<int>(target_w * scale), work_w);
      int phys_h = (std::min)(static_cast<int>(target_h * scale), work_h);
      int phys_x = work_area.left + (work_w - phys_w) / 2;
      int phys_y = work_area.top + (work_h - phys_h) / 2;
      RECT initial_rect{phys_x, phys_y, phys_x + phys_w, phys_y + phys_h};
      created = window.CreatePhysical(L"\u7406\u5802", initial_rect);
    } else {
      created = window.Create(L"\u7406\u5802", origin, size);
    }
  }
  if (!created) {
    if (instance_mutex != nullptr) ::CloseHandle(instance_mutex);
    ::CoUninitialize();
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  if (instance_mutex != nullptr) {
    ::CloseHandle(instance_mutex);
  }
  return EXIT_SUCCESS;
}
