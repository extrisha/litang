#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter_windows.h>
#include <windows.h>

#include <algorithm>
#include <csignal>
#include <cstdlib>
#include <cstdio>
#include <cstdint>
#include <cstring>
#include <exception>

#include "flutter_window.h"
#include "utils.h"

namespace {

void AppendCrashLogLine(const char* line) {
  if (line == nullptr || line[0] == '\0') return;
  wchar_t local_app_data[MAX_PATH]{};
  DWORD env_len = ::GetEnvironmentVariableW(
      L"LOCALAPPDATA", local_app_data, MAX_PATH);
  if (env_len == 0 || env_len >= MAX_PATH - 32) return;
  wchar_t dir_path[MAX_PATH]{};
  wchar_t log_path[MAX_PATH]{};
  int dir_n = std::swprintf(dir_path, MAX_PATH, L"%ls\\LiTang", local_app_data);
  int log_n = std::swprintf(
      log_path, MAX_PATH, L"%ls\\LiTang\\crash.log", local_app_data);
  if (dir_n <= 0 || log_n <= 0) return;
  ::CreateDirectoryW(dir_path, nullptr);
  HANDLE file = ::CreateFileW(
      log_path, FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE,
      nullptr, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return;
  DWORD written = 0;
  const size_t len = std::strlen(line);
  if (len > 0) {
    ::WriteFile(file, line, static_cast<DWORD>(len), &written, nullptr);
  }
  ::CloseHandle(file);
}

LONG WINAPI WriteCrashLogFilter(EXCEPTION_POINTERS* info) {
  SYSTEMTIME st{};
  ::GetSystemTime(&st);
  const DWORD code = (info != nullptr && info->ExceptionRecord != nullptr)
                         ? info->ExceptionRecord->ExceptionCode
                         : 0;
  void* addr = (info != nullptr && info->ExceptionRecord != nullptr)
                   ? info->ExceptionRecord->ExceptionAddress
                   : nullptr;
  HMODULE mod = nullptr;
  wchar_t mod_path_w[MAX_PATH]{};
  char mod_path[MAX_PATH * 3]{};
  uintptr_t rva = 0;
  if (addr != nullptr &&
      ::GetModuleHandleExW(
          GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
              GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
          reinterpret_cast<LPCWSTR>(addr), &mod) &&
      mod != nullptr) {
    DWORD mod_len = ::GetModuleFileNameW(mod, mod_path_w, MAX_PATH);
    if (mod_len > 0 && mod_len < MAX_PATH) {
      ::WideCharToMultiByte(CP_UTF8, 0, mod_path_w,
                            static_cast<int>(mod_len), mod_path,
                            static_cast<int>(sizeof(mod_path) - 1),
                            nullptr, nullptr);
    }
    rva = reinterpret_cast<uintptr_t>(addr) -
          reinterpret_cast<uintptr_t>(mod);
  }
  if (mod_path[0] == '\0') {
    std::snprintf(mod_path, sizeof(mod_path), "<unknown>");
  }
  char line[1024]{};
  int n = std::snprintf(
      line, sizeof(line),
      "%04u-%02u-%02uT%02u:%02u:%02u.%03uZ code=0x%08lX addr=0x%p "
      "rva=0x%llX module=%s\r\n",
      static_cast<unsigned>(st.wYear), static_cast<unsigned>(st.wMonth),
      static_cast<unsigned>(st.wDay), static_cast<unsigned>(st.wHour),
      static_cast<unsigned>(st.wMinute), static_cast<unsigned>(st.wSecond),
      static_cast<unsigned>(st.wMilliseconds),
      static_cast<unsigned long>(code), addr,
      static_cast<unsigned long long>(rva), mod_path);
  if (n > 0) {
    AppendCrashLogLine(line);
  }
  return EXCEPTION_CONTINUE_SEARCH;
}

[[noreturn]] void CrashTerminateHandler() {
  SYSTEMTIME st{};
  ::GetSystemTime(&st);
  char line[256]{};
  int n = std::snprintf(
      line, sizeof(line),
      "%04u-%02u-%02uT%02u:%02u:%02u.%03uZ reason=std::terminate\r\n",
      static_cast<unsigned>(st.wYear), static_cast<unsigned>(st.wMonth),
      static_cast<unsigned>(st.wDay), static_cast<unsigned>(st.wHour),
      static_cast<unsigned>(st.wMinute), static_cast<unsigned>(st.wSecond),
      static_cast<unsigned>(st.wMilliseconds));
  if (n > 0) {
    AppendCrashLogLine(line);
  }
  std::abort();
}

void CrashInvalidParameterHandler(const wchar_t* expression,
                                  const wchar_t* function,
                                  const wchar_t* file,
                                  unsigned int line_no,
                                  uintptr_t reserved) {
  (void)expression;
  (void)function;
  (void)file;
  (void)reserved;
  SYSTEMTIME st{};
  ::GetSystemTime(&st);
  char line[256]{};
  int n = std::snprintf(
      line, sizeof(line),
      "%04u-%02u-%02uT%02u:%02u:%02u.%03uZ reason=invalid_parameter line=%u\r\n",
      static_cast<unsigned>(st.wYear), static_cast<unsigned>(st.wMonth),
      static_cast<unsigned>(st.wDay), static_cast<unsigned>(st.wHour),
      static_cast<unsigned>(st.wMinute), static_cast<unsigned>(st.wSecond),
      static_cast<unsigned>(st.wMilliseconds), line_no);
  if (n > 0) {
    AppendCrashLogLine(line);
  }
  std::abort();
}

void CrashAbortSignalHandler(int signal_code) {
  SYSTEMTIME st{};
  ::GetSystemTime(&st);
  char line[256]{};
  int n = std::snprintf(
      line, sizeof(line),
      "%04u-%02u-%02uT%02u:%02u:%02u.%03uZ reason=SIGABRT signal=%d\r\n",
      static_cast<unsigned>(st.wYear), static_cast<unsigned>(st.wMonth),
      static_cast<unsigned>(st.wDay), static_cast<unsigned>(st.wHour),
      static_cast<unsigned>(st.wMinute), static_cast<unsigned>(st.wSecond),
      static_cast<unsigned>(st.wMilliseconds), signal_code);
  if (n > 0) {
    AppendCrashLogLine(line);
  }
  std::signal(SIGABRT, SIG_DFL);
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  HANDLE instance_mutex = ::CreateMutexW(
      nullptr, TRUE, L"Local\\LiTang_SingleInstance_8E9A7A4C");
  if (instance_mutex != nullptr &&
      ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = nullptr;
    for (int attempt = 0; attempt < 6; ++attempt) {
      existing = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"\u7406\u5802");
      if (existing != nullptr) {
        break;
      }
      ::Sleep(40);
    }
    if (existing != nullptr) {
      DWORD existing_pid = 0;
      ::GetWindowThreadProcessId(existing, &existing_pid);
      if (existing_pid != 0) {
        ::AllowSetForegroundWindow(existing_pid);
      }
      const UINT activate_msg =
          ::RegisterWindowMessageW(kActivateInstanceMessageName);
      DWORD_PTR handled = 0;
      const BOOL sent =
          activate_msg != 0 &&
          ::SendMessageTimeoutW(existing, activate_msg, 0, 0, SMTO_ABORTIFHUNG,
                                1000, &handled) != 0;
      if (!sent || handled == 0) {
        if (!::IsWindowVisible(existing)) {
          ::ShowWindowAsync(existing, SW_SHOW);
        }
        if (::IsIconic(existing)) {
          ::ShowWindowAsync(existing, SW_RESTORE);
        }
        ::SetForegroundWindow(existing);
      }
    }
    ::CloseHandle(instance_mutex);
    return EXIT_SUCCESS;
  }

  ::SetUnhandledExceptionFilter(WriteCrashLogFilter);
  std::set_terminate(CrashTerminateHandler);
  ::_set_invalid_parameter_handler(CrashInvalidParameterHandler);
  std::signal(SIGABRT, CrashAbortSignalHandler);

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
