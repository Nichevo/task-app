#include "window_place.h"

#include <flutter_windows.h>

#include <algorithm>

namespace {

constexpr const wchar_t kKey[] = L"Software\\TaskBlocks";
constexpr const wchar_t kValue[] = L"WindowPlace";
constexpr const wchar_t kReopen[] = L"Reopen";
constexpr DWORD kVersion = 1;

// The size the first time, before the screen's scaling.
constexpr int kFirstWidth = 1440;
constexpr int kFirstHeight = 860;
constexpr int kLeastWidth = 400;
constexpr int kLeastHeight = 300;

// What is kept, in pixels on the desktop that all the screens share.
struct Place {
  DWORD version;
  RECT rect;
  DWORD dpi;
  DWORD maximised;
};

int Scaled(int size, UINT dpi) {
  return ::MulDiv(size, static_cast<int>(dpi), 96);
}

MONITORINFO InfoOf(HMONITOR monitor) {
  MONITORINFO info{};
  info.cbSize = sizeof(info);
  ::GetMonitorInfoW(monitor, &info);
  return info;
}

// Whether enough of the title bar is on a screen to take hold of the window.
// It isn't when that screen has gone since, such as a laptop off its dock.
bool CanBeReached(const RECT& rect, UINT dpi) {
  RECT title = rect;
  title.bottom = title.top + Scaled(32, dpi);
  HMONITOR monitor = ::MonitorFromRect(&title, MONITOR_DEFAULTTONULL);
  if (monitor == nullptr) return false;
  const RECT work = InfoOf(monitor).rcWork;
  RECT seen;
  return ::IntersectRect(&seen, &title, &work) &&
         seen.right - seen.left >= Scaled(120, dpi) &&
         seen.bottom - seen.top >= Scaled(16, dpi);
}

bool ReadPlace(Place* place) {
  DWORD reopen = 1;
  DWORD reopen_size = sizeof(reopen);
  if (::RegGetValueW(HKEY_CURRENT_USER, kKey, kReopen, RRF_RT_REG_DWORD,
                     nullptr, &reopen, &reopen_size) == ERROR_SUCCESS &&
      reopen == 0) {
    return false;
  }
  DWORD size = sizeof(*place);
  return ::RegGetValueW(HKEY_CURRENT_USER, kKey, kValue, RRF_RT_REG_BINARY,
                        nullptr, place, &size) == ERROR_SUCCESS &&
         size == sizeof(*place) && place->version == kVersion &&
         place->dpi > 0 && place->rect.right > place->rect.left &&
         place->rect.bottom > place->rect.top;
}

}  // namespace

bool RestoreWindowPlace(HWND window) {
  Place place{};
  const bool known = ReadPlace(&place);
  RECT rect = place.rect;
  HMONITOR monitor =
      known ? ::MonitorFromRect(&rect, MONITOR_DEFAULTTONEAREST)
            : ::MonitorFromPoint(POINT{0, 0}, MONITOR_DEFAULTTOPRIMARY);
  const RECT work = InfoOf(monitor).rcWork;
  const UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);

  // The same size to the eye if the screen's scaling has changed since. The
  // edges of a window reach a little past the screen when it is snapped.
  int width = Scaled(kFirstWidth, dpi);
  int height = Scaled(kFirstHeight, dpi);
  int most_width = (work.right - work.left) * 9 / 10;
  int most_height = (work.bottom - work.top) * 9 / 10;
  if (known) {
    const int was = static_cast<int>(place.dpi);
    width = ::MulDiv(rect.right - rect.left, static_cast<int>(dpi), was);
    height = ::MulDiv(rect.bottom - rect.top, static_cast<int>(dpi), was);
    most_width = work.right - work.left + Scaled(16, dpi);
    most_height = work.bottom - work.top + Scaled(16, dpi);
  }
  width = std::min(std::max(width, Scaled(kLeastWidth, dpi)), most_width);
  height = std::min(std::max(height, Scaled(kLeastHeight, dpi)), most_height);
  rect.right = rect.left + width;
  rect.bottom = rect.top + height;

  if (!known || !CanBeReached(rect, dpi)) {
    rect.left = work.left + (work.right - work.left - width) / 2;
    rect.top = work.top + (work.bottom - work.top - height) / 2;
  }

  // Twice: on the way to a screen with other scaling, Windows changes the size.
  for (int i = 0; i < 2; i++) {
    ::SetWindowPos(window, nullptr, rect.left, rect.top, width, height,
                   SWP_NOZORDER | SWP_NOACTIVATE);
  }
  return known && place.maximised != 0;
}

void ShowWindowInPlace(HWND window, bool maximised, bool minimised) {
  if (!::IsWindowVisible(window)) {
    ::ShowWindow(window, minimised   ? SW_SHOWMINNOACTIVE
                         : maximised ? SW_SHOWMAXIMIZED
                                     : SW_SHOWNORMAL);
  }
  // Also when Windows followed the shortcut's own setting for the first call.
  if (!maximised || ::IsZoomed(window)) return;
  if (!::IsIconic(window)) {
    ::ShowWindow(window, SW_SHOWMAXIMIZED);
    return;
  }
  WINDOWPLACEMENT placement{};
  placement.length = sizeof(placement);
  if (!::GetWindowPlacement(window, &placement)) return;
  placement.flags |= WPF_RESTORETOMAXIMIZED;
  placement.showCmd = SW_SHOWMINNOACTIVE;
  ::SetWindowPlacement(window, &placement);
}

void WriteReopen(bool on) {
  const DWORD value = on ? 1 : 0;
  ::RegSetKeyValueW(HKEY_CURRENT_USER, kKey, kReopen, REG_DWORD, &value,
                    sizeof(value));
}

void SaveWindowPlace(HWND window) {
  if (!::IsWindowVisible(window)) return;
  WINDOWPLACEMENT placement{};
  placement.length = sizeof(placement);
  if (!::GetWindowPlacement(window, &placement)) return;

  const bool minimised = ::IsIconic(window) != FALSE;
  const bool maximised =
      ::IsZoomed(window) ||
      (minimised && (placement.flags & WPF_RESTORETOMAXIMIZED) != 0);
  Place place{};
  place.version = kVersion;
  place.maximised = maximised ? 1 : 0;
  if (minimised || maximised) {
    // The place it goes back to, which Windows counts from the edge of the
    // taskbar when that is on the left or at the top.
    place.rect = placement.rcNormalPosition;
    const MONITORINFO info =
        InfoOf(::MonitorFromRect(&place.rect, MONITOR_DEFAULTTONEAREST));
    ::OffsetRect(&place.rect, info.rcWork.left - info.rcMonitor.left,
                 info.rcWork.top - info.rcMonitor.top);
  } else {
    // As it is on the screen, so a window snapped to one side comes back there.
    if (!::GetWindowRect(window, &place.rect)) return;
  }
  place.dpi = FlutterDesktopGetDpiForMonitor(
      ::MonitorFromRect(&place.rect, MONITOR_DEFAULTTONEAREST));
  ::RegSetKeyValueW(HKEY_CURRENT_USER, kKey, kValue, REG_BINARY, &place,
                    sizeof(place));
}
