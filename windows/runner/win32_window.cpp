#include "win32_window.h"

#include <dwmapi.h>
#include <flutter_windows.h>
#include <shellapi.h>
#include <windowsx.h>

#include <algorithm>

#include "resource.h"

namespace {

/// Window attribute that enables dark mode window decorations.
///
/// Redefined in case the developer's machine has a Windows SDK older than
/// version 10.0.22000.0.
/// See: https://docs.microsoft.com/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute
#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif
#ifndef DWMWA_BORDER_COLOR
#define DWMWA_BORDER_COLOR 34
#endif
#ifndef DWMWA_CAPTION_COLOR
#define DWMWA_CAPTION_COLOR 35
#endif

constexpr const wchar_t kWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

/// Registry key for app theme preference.
///
/// A value of 0 indicates apps should use dark mode. A non-zero or missing
/// value indicates apps should use light mode.
constexpr const wchar_t kGetPreferredBrightnessRegKey[] =
  L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
constexpr const wchar_t kGetPreferredBrightnessRegValue[] = L"AppsUseLightTheme";
constexpr const wchar_t kWindowStateRegKey[] = L"Software\\LiTang\\Window";

// The number of Win32Window objects that currently exist.
static int g_active_window_count = 0;

using EnableNonClientDpiScaling = BOOL __stdcall(HWND hwnd);
using GetSystemMetricsForDpiFn = int WINAPI(int nIndex, UINT dpi);

// Scale helper to convert logical scaler values to physical using passed in
// scale factor
int Scale(int source, double scale_factor) {
  return static_cast<int>(source * scale_factor);
}

int GetMetricForDpi(int index, UINT dpi) {
  static HMODULE user32 = ::GetModuleHandleA("User32.dll");
  static auto get_metrics_for_dpi =
      user32 ? reinterpret_cast<GetSystemMetricsForDpiFn*>(
                   ::GetProcAddress(user32, "GetSystemMetricsForDpi"))
             : nullptr;
  if (get_metrics_for_dpi != nullptr && dpi > 0) {
    return get_metrics_for_dpi(index, dpi);
  }
  return ::GetSystemMetrics(index);
}

int ResizeBorderForWindow(HWND hwnd) {
  HMONITOR monitor = ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
  UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  double scale_factor = dpi > 0 ? dpi / 96.0 : 1.0;
  return (std::max)(4, Scale(6, scale_factor));
}

// Dynamically loads the |EnableNonClientDpiScaling| from the User32 module.
// This API is only needed for PerMonitor V1 awareness mode.
void EnableFullDpiSupportIfAvailable(HWND hwnd) {
  HMODULE user32_module = LoadLibraryA("User32.dll");
  if (!user32_module) {
    return;
  }
  auto enable_non_client_dpi_scaling =
      reinterpret_cast<EnableNonClientDpiScaling*>(
          GetProcAddress(user32_module, "EnableNonClientDpiScaling"));
  if (enable_non_client_dpi_scaling != nullptr) {
    enable_non_client_dpi_scaling(hwnd);
  }
  FreeLibrary(user32_module);
}

}  // namespace

// Manages the Win32Window's window class registration.
class WindowClassRegistrar {
 public:
  ~WindowClassRegistrar() = default;

  // Returns the singleton registrar instance.
  static WindowClassRegistrar* GetInstance() {
    if (!instance_) {
      instance_ = new WindowClassRegistrar();
    }
    return instance_;
  }

  // Returns the name of the window class, registering the class if it hasn't
  // previously been registered.
  const wchar_t* GetWindowClass();

  // Unregisters the window class. Should only be called if there are no
  // instances of the window.
  void UnregisterWindowClass();

 private:
  WindowClassRegistrar() = default;

  static WindowClassRegistrar* instance_;

  bool class_registered_ = false;
};

WindowClassRegistrar* WindowClassRegistrar::instance_ = nullptr;

const wchar_t* WindowClassRegistrar::GetWindowClass() {
  if (!class_registered_) {
    WNDCLASS window_class{};
    window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
    window_class.lpszClassName = kWindowClassName;
    window_class.style = CS_HREDRAW | CS_VREDRAW;
    window_class.cbClsExtra = 0;
    window_class.cbWndExtra = 0;
    window_class.hInstance = GetModuleHandle(nullptr);
    window_class.hIcon =
        LoadIcon(window_class.hInstance, MAKEINTRESOURCE(IDI_APP_ICON));
    window_class.hbrBackground = 0;
    window_class.lpszMenuName = nullptr;
    window_class.lpfnWndProc = Win32Window::WndProc;
    RegisterClass(&window_class);
    class_registered_ = true;
  }
  return kWindowClassName;
}

void WindowClassRegistrar::UnregisterWindowClass() {
  UnregisterClass(kWindowClassName, nullptr);
  class_registered_ = false;
}

Win32Window::Win32Window() {
  ++g_active_window_count;
}

Win32Window::~Win32Window() {
  --g_active_window_count;
  Destroy();
}

bool Win32Window::Create(const std::wstring& title,
                         const Point& origin,
                         const Size& size) {
  const POINT target_point = {static_cast<LONG>(origin.x),
                              static_cast<LONG>(origin.y)};
  HMONITOR monitor = MonitorFromPoint(target_point, MONITOR_DEFAULTTONEAREST);
  UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  double scale_factor = dpi > 0 ? dpi / 96.0 : 1.0;

  RECT physical_rect{};
  physical_rect.left = Scale(origin.x, scale_factor);
  physical_rect.top = Scale(origin.y, scale_factor);
  physical_rect.right = physical_rect.left + Scale(static_cast<int>(size.width), scale_factor);
  physical_rect.bottom = physical_rect.top + Scale(static_cast<int>(size.height), scale_factor);
  return CreatePhysical(title, physical_rect);
}

bool Win32Window::CreatePhysical(const std::wstring& title, const RECT& rect) {
  Destroy();

  const wchar_t* window_class =
      WindowClassRegistrar::GetInstance()->GetWindowClass();

  HWND window = CreateWindow(
      window_class, title.c_str(), WS_OVERLAPPEDWINDOW,
      rect.left, rect.top, rect.right - rect.left, rect.bottom - rect.top,
      nullptr, nullptr, GetModuleHandle(nullptr), this);

  if (!window) {
    return false;
  }

  UpdateTheme(window);

  const MARGINS margins = {0, 0, 0, 1};
  ::DwmExtendFrameIntoClientArea(window, &margins);
  ::SetWindowPos(window, nullptr, 0, 0, 0, 0,
                 SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER |
                     SWP_NOACTIVATE);

  return OnCreate();
}

void Win32Window::SetStartMaximized(bool maximized) {
  start_maximized_ = maximized;
}

bool Win32Window::Show() {
  return ShowWindow(window_handle_,
                    start_maximized_ ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL);
}

void Win32Window::SaveWindowState() {
  if (!window_handle_) return;
  RECT r{};
  const bool iconic_now = (::IsIconic(window_handle_) != FALSE);
  const bool zoomed_now = (::IsZoomed(window_handle_) != FALSE);
  bool maximized_now = zoomed_now;
  if (zoomed_now || iconic_now) {
    WINDOWPLACEMENT wp{};
    wp.length = sizeof(wp);
    if (!::GetWindowPlacement(window_handle_, &wp)) return;
    r = wp.rcNormalPosition;
    maximized_now = zoomed_now || ((wp.flags & WPF_RESTORETOMAXIMIZED) != 0);
    HMONITOR monitor =
        ::MonitorFromRect(&r, MONITOR_DEFAULTTONEAREST);
    MONITORINFO mi{};
    mi.cbSize = sizeof(mi);
    if (::GetMonitorInfo(monitor, &mi)) {
      const LONG dx = mi.rcWork.left - mi.rcMonitor.left;
      const LONG dy = mi.rcWork.top - mi.rcMonitor.top;
      ::OffsetRect(&r, dx, dy);
    }
  } else {
    if (!::GetWindowRect(window_handle_, &r)) return;
  }
  if (r.right - r.left < 300 || r.bottom - r.top < 300) return;

  HKEY key = nullptr;
  if (::RegCreateKeyExW(HKEY_CURRENT_USER, kWindowStateRegKey, 0, nullptr,
                        REG_OPTION_NON_VOLATILE, KEY_WRITE, nullptr, &key,
                        nullptr) != ERROR_SUCCESS) {
    return;
  }
  DWORD left = static_cast<DWORD>(r.left);
  DWORD top = static_cast<DWORD>(r.top);
  DWORD width = static_cast<DWORD>(r.right - r.left);
  DWORD height = static_cast<DWORD>(r.bottom - r.top);
  DWORD maximized = maximized_now ? 1 : 0;
  ::RegSetValueExW(key, L"Left", 0, REG_DWORD,
                   reinterpret_cast<const BYTE*>(&left), sizeof(left));
  ::RegSetValueExW(key, L"Top", 0, REG_DWORD,
                   reinterpret_cast<const BYTE*>(&top), sizeof(top));
  ::RegSetValueExW(key, L"Width", 0, REG_DWORD,
                   reinterpret_cast<const BYTE*>(&width), sizeof(width));
  ::RegSetValueExW(key, L"Height", 0, REG_DWORD,
                   reinterpret_cast<const BYTE*>(&height), sizeof(height));
  ::RegSetValueExW(key, L"Maximized", 0, REG_DWORD,
                   reinterpret_cast<const BYTE*>(&maximized),
                   sizeof(maximized));
  ::RegCloseKey(key);
}

bool Win32Window::LoadSavedWindowState(RECT* rect, bool* maximized) {
  if (rect == nullptr || maximized == nullptr) return false;
  HKEY key = nullptr;
  if (::RegOpenKeyExW(HKEY_CURRENT_USER, kWindowStateRegKey, 0, KEY_READ,
                      &key) != ERROR_SUCCESS) {
    return false;
  }
  auto read_dword = [key](const wchar_t* name, DWORD* out) -> bool {
    DWORD size = sizeof(DWORD);
    DWORD type = 0;
    return ::RegQueryValueExW(key, name, nullptr, &type,
                              reinterpret_cast<BYTE*>(out), &size) ==
               ERROR_SUCCESS &&
           type == REG_DWORD && size == sizeof(DWORD);
  };
  DWORD left_raw = 0, top_raw = 0, width = 0, height = 0, max_raw = 0;
  bool ok = read_dword(L"Left", &left_raw) && read_dword(L"Top", &top_raw) &&
            read_dword(L"Width", &width) && read_dword(L"Height", &height);
  read_dword(L"Maximized", &max_raw);
  ::RegCloseKey(key);
  if (!ok || width < 400 || height < 400 || width > 10000 || height > 10000) {
    return false;
  }
  RECT candidate{};
  candidate.left = static_cast<LONG>(static_cast<int32_t>(left_raw));
  candidate.top = static_cast<LONG>(static_cast<int32_t>(top_raw));
  candidate.right = candidate.left + static_cast<LONG>(width);
  candidate.bottom = candidate.top + static_cast<LONG>(height);
  RECT title_band{};
  title_band.left = candidate.left;
  title_band.top = candidate.top;
  title_band.right =
      candidate.left + (std::min)(static_cast<LONG>(width), LONG{160});
  title_band.bottom = candidate.top + 38;
  HMONITOR title_monitor =
      ::MonitorFromRect(&title_band, MONITOR_DEFAULTTONULL);
  if (title_monitor == nullptr) {
    return false;
  }
  MONITORINFO mi{};
  mi.cbSize = sizeof(mi);
  RECT intersection{};
  if (!::GetMonitorInfo(title_monitor, &mi) ||
      !::IntersectRect(&intersection, &title_band, &mi.rcWork)) {
    return false;
  }
  *rect = candidate;
  *maximized = (max_raw != 0);
  return true;
}

// static
LRESULT CALLBACK Win32Window::WndProc(HWND const window,
                                      UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto window_struct = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(window_struct->lpCreateParams));

    auto that = static_cast<Win32Window*>(window_struct->lpCreateParams);
    EnableFullDpiSupportIfAvailable(window);
    that->window_handle_ = window;
  } else if (Win32Window* that = GetThisFromHandle(window)) {
    return that->MessageHandler(window, message, wparam, lparam);
  }

  return DefWindowProc(window, message, wparam, lparam);
}

LRESULT
Win32Window::MessageHandler(HWND hwnd,
                            UINT const message,
                            WPARAM const wparam,
                            LPARAM const lparam) noexcept {
  switch (message) {
    case WM_CLOSE:
      SaveWindowState();
      break;

    case WM_DESTROY:
      window_handle_ = nullptr;
      Destroy();
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;

    case WM_NCDESTROY:
      ::SetWindowLongPtr(hwnd, GWLP_USERDATA, 0);
      return ::DefWindowProc(hwnd, message, wparam, lparam);

    case WM_DPICHANGED: {
      auto newRectSize = reinterpret_cast<RECT*>(lparam);
      LONG newWidth = newRectSize->right - newRectSize->left;
      LONG newHeight = newRectSize->bottom - newRectSize->top;

      SetWindowPos(hwnd, nullptr, newRectSize->left, newRectSize->top, newWidth,
                   newHeight, SWP_NOZORDER | SWP_NOACTIVATE);

      return 0;
    }
    case WM_SIZE: {
      RECT rect = GetClientArea();
      if (child_content_ != nullptr) {
        // Size and position the child window.
        MoveWindow(child_content_, rect.left, rect.top, rect.right - rect.left,
                   rect.bottom - rect.top, TRUE);
      }
      return 0;
    }

    case WM_NCCALCSIZE: {
      if (wparam == TRUE) {
        auto params = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam);
        if (::IsZoomed(hwnd)) {
          HMONITOR monitor =
              ::MonitorFromRect(&params->rgrc[0], MONITOR_DEFAULTTONEAREST);
          UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
          int pad_x = GetMetricForDpi(SM_CXFRAME, dpi) +
                      GetMetricForDpi(SM_CXPADDEDBORDER, dpi);
          int pad_y = GetMetricForDpi(SM_CYFRAME, dpi) +
                      GetMetricForDpi(SM_CXPADDEDBORDER, dpi);
          params->rgrc[0].left += pad_x;
          params->rgrc[0].top += pad_y;
          params->rgrc[0].right -= pad_x;
          params->rgrc[0].bottom -= pad_y;

          APPBARDATA abd{};
          abd.cbSize = sizeof(abd);
          UINT state = static_cast<UINT>(::SHAppBarMessage(ABM_GETSTATE, &abd));
          if ((state & ABS_AUTOHIDE) != 0) {
            bool adjusted = false;
            MONITORINFO mi{};
            mi.cbSize = sizeof(mi);
            if (::GetMonitorInfo(monitor, &mi)) {
              const UINT edges[] = {ABE_LEFT, ABE_TOP, ABE_RIGHT, ABE_BOTTOM};
              for (UINT edge : edges) {
                APPBARDATA edge_data{};
                edge_data.cbSize = sizeof(edge_data);
                edge_data.uEdge = edge;
                edge_data.rc = mi.rcMonitor;
                if (::SHAppBarMessage(ABM_GETAUTOHIDEBAREX, &edge_data) != 0) {
                  adjusted = true;
                  switch (edge) {
                    case ABE_LEFT:
                      params->rgrc[0].left += 1;
                      break;
                    case ABE_TOP:
                      params->rgrc[0].top += 1;
                      break;
                    case ABE_RIGHT:
                      params->rgrc[0].right -= 1;
                      break;
                    case ABE_BOTTOM:
                      params->rgrc[0].bottom -= 1;
                      break;
                  }
                }
              }
            }
            if (!adjusted) {
              APPBARDATA pos_data{};
              pos_data.cbSize = sizeof(pos_data);
              if (::SHAppBarMessage(ABM_GETTASKBARPOS, &pos_data)) {
                HMONITOR tb_monitor =
                    ::MonitorFromRect(&pos_data.rc, MONITOR_DEFAULTTONEAREST);
                if (tb_monitor == monitor) {
                  switch (pos_data.uEdge) {
                    case ABE_LEFT:
                      params->rgrc[0].left += 1;
                      break;
                    case ABE_TOP:
                      params->rgrc[0].top += 1;
                      break;
                    case ABE_RIGHT:
                      params->rgrc[0].right -= 1;
                      break;
                    case ABE_BOTTOM:
                      params->rgrc[0].bottom -= 1;
                      break;
                  }
                }
              }
            }
          }
        }
      }
      return 0;
    }

    case WM_NCACTIVATE:
      return ::DefWindowProc(hwnd, message, wparam, static_cast<LPARAM>(-1));

    case WM_NCHITTEST: {
      if (!::IsZoomed(hwnd)) {
        RECT rect{};
        if (::GetWindowRect(hwnd, &rect)) {
          int x = GET_X_LPARAM(lparam);
          int y = GET_Y_LPARAM(lparam);
          const int border = ResizeBorderForWindow(hwnd);
          bool left = x >= rect.left && x < rect.left + border;
          bool right = x >= rect.right - border && x < rect.right;
          bool top = y >= rect.top && y < rect.top + border;
          bool bottom = y >= rect.bottom - border && y < rect.bottom;
          if (top && left) return HTTOPLEFT;
          if (top && right) return HTTOPRIGHT;
          if (bottom && left) return HTBOTTOMLEFT;
          if (bottom && right) return HTBOTTOMRIGHT;
          if (top) return HTTOP;
          if (bottom) return HTBOTTOM;
          if (left) return HTLEFT;
          if (right) return HTRIGHT;
        }
      }
      break;
    }

    case WM_GETMINMAXINFO: {
      auto min_max = reinterpret_cast<MINMAXINFO*>(lparam);
      HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
      UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
      double scale_factor = dpi > 0 ? dpi / 96.0 : 1.0;
      int min_w = Scale(520, scale_factor);
      int min_h = Scale(600, scale_factor);
      MONITORINFO mi{};
      mi.cbSize = sizeof(mi);
      if (::GetMonitorInfo(monitor, &mi)) {
        int work_w = mi.rcWork.right - mi.rcWork.left;
        int work_h = mi.rcWork.bottom - mi.rcWork.top;
        if (work_w > 0) min_w = (std::min)(min_w, work_w);
        if (work_h > 0) min_h = (std::min)(min_h, work_h);
      }
      min_max->ptMinTrackSize.x = min_w;
      min_max->ptMinTrackSize.y = min_h;
      return 0;
    }

    case WM_ACTIVATE:
      if (LOWORD(wparam) != WA_INACTIVE && child_content_ != nullptr) {
        SetFocus(child_content_);
      }
      return 0;

    case WM_DWMCOLORIZATIONCOLORCHANGED:
      UpdateTheme(hwnd);
      return 0;
  }

  return DefWindowProc(hwnd, message, wparam, lparam);
}

void Win32Window::Destroy() {
  OnDestroy();

  if (child_content_ != nullptr && original_child_wnd_proc_ != nullptr) {
    SetWindowLongPtr(child_content_, GWLP_WNDPROC,
                     reinterpret_cast<LONG_PTR>(original_child_wnd_proc_));
    RemovePropW(child_content_, L"LitangOrigWndProc");
    original_child_wnd_proc_ = nullptr;
  }
  child_content_ = nullptr;

  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
  if (g_active_window_count == 0) {
    WindowClassRegistrar::GetInstance()->UnregisterWindowClass();
  }
}

// static
LRESULT CALLBACK Win32Window::ChildWndProc(HWND const window,
                                            UINT const message,
                                            WPARAM const wparam,
                                            LPARAM const lparam) noexcept {
  auto orig_proc = reinterpret_cast<WNDPROC>(
      GetPropW(window, L"LitangOrigWndProc"));
  if (message == WM_NCHITTEST) {
    HWND parent = ::GetParent(window);
    if (parent != nullptr && !::IsZoomed(parent)) {
      RECT rect;
      if (::GetWindowRect(parent, &rect)) {
        int x = GET_X_LPARAM(lparam);
        int y = GET_Y_LPARAM(lparam);
        const int border = ResizeBorderForWindow(parent);
        if (x < rect.left + border || x >= rect.right - border ||
            y < rect.top + border || y >= rect.bottom - border) {
          return HTTRANSPARENT;
        }
      }
    }
  }
  if (orig_proc != nullptr) {
    return CallWindowProc(orig_proc, window, message, wparam, lparam);
  }
  return DefWindowProc(window, message, wparam, lparam);
}

Win32Window* Win32Window::GetThisFromHandle(HWND const window) noexcept {
  return reinterpret_cast<Win32Window*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
}

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  original_child_wnd_proc_ = reinterpret_cast<WNDPROC>(
      GetWindowLongPtr(content, GWLP_WNDPROC));
  if (original_child_wnd_proc_ != nullptr) {
    SetPropW(content, L"LitangOrigWndProc",
             reinterpret_cast<HANDLE>(original_child_wnd_proc_));
    SetWindowLongPtr(content, GWLP_WNDPROC,
                     reinterpret_cast<LONG_PTR>(Win32Window::ChildWndProc));
  }
  RECT frame = GetClientArea();

  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);

  SetFocus(child_content_);
}

RECT Win32Window::GetClientArea() {
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

HWND Win32Window::GetHandle() {
  return window_handle_;
}

void Win32Window::SetQuitOnClose(bool quit_on_close) {
  quit_on_close_ = quit_on_close;
}

bool Win32Window::OnCreate() {
  // No-op; provided for subclasses.
  return true;
}

void Win32Window::OnDestroy() {
  // No-op; provided for subclasses.
}

void Win32Window::UpdateTheme(HWND const window) {
  DWORD light_mode;
  DWORD light_mode_size = sizeof(light_mode);
  LSTATUS result = RegGetValue(HKEY_CURRENT_USER, kGetPreferredBrightnessRegKey,
                               kGetPreferredBrightnessRegValue,
                               RRF_RT_REG_DWORD, nullptr, &light_mode,
                               &light_mode_size);

  if (result == ERROR_SUCCESS) {
    BOOL enable_dark_mode = light_mode == 0;
    DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE,
                          &enable_dark_mode, sizeof(enable_dark_mode));
  }
}

void Win32Window::SetDarkMode(bool dark) {
  if (!window_handle_) return;
  BOOL enable_dark_mode = dark ? TRUE : FALSE;
  ::DwmSetWindowAttribute(window_handle_, DWMWA_USE_IMMERSIVE_DARK_MODE,
                          &enable_dark_mode, sizeof(enable_dark_mode));
}

void Win32Window::SetFrameColors(uint32_t border_color_ref,
                                 uint32_t caption_color_ref) {
  if (!window_handle_) return;
  COLORREF border = static_cast<COLORREF>(border_color_ref);
  COLORREF caption = static_cast<COLORREF>(caption_color_ref);
  ::DwmSetWindowAttribute(window_handle_, DWMWA_BORDER_COLOR, &border,
                          sizeof(border));
  ::DwmSetWindowAttribute(window_handle_, DWMWA_CAPTION_COLOR, &caption,
                          sizeof(caption));
}

void Win32Window::BringToFront() {
  if (!window_handle_) return;
  if (!::IsWindowVisible(window_handle_)) {
    ::ShowWindow(window_handle_, SW_SHOW);
  }
  if (::IsIconic(window_handle_)) {
    ::ShowWindow(window_handle_, SW_RESTORE);
  }
  ::SetForegroundWindow(window_handle_);
}
