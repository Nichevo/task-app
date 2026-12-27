#include "background.h"

#include <windowsx.h>

#include <string>

#include "resource.h"

namespace {

constexpr const wchar_t kKey[] = L"Software\\TaskBlocks";
constexpr const wchar_t kKeepRunning[] = L"KeepRunning";

constexpr const wchar_t kRun[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr const wchar_t kApproved[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Explorer"
    L"\\StartupApproved\\Run";
constexpr const wchar_t kName[] = L"Task Blocks";

constexpr UINT kIconMessage = WM_APP + 0x54;
constexpr UINT kIconId = 1;

// Sent to every window when the taskbar has (re)started, without its icons.
UINT TaskbarCreated() {
  static const UINT message = ::RegisterWindowMessageW(L"TaskbarCreated");
  return message;
}

std::wstring OwnPath() {
  std::wstring path(MAX_PATH, L'\0');
  for (;;) {
    const DWORD size = ::GetModuleFileNameW(nullptr, path.data(),
                                            static_cast<DWORD>(path.size()));
    if (size == 0) return std::wstring();
    if (size < path.size()) {
      path.resize(size);
      return path;
    }
    path.resize(path.size() * 2);
  }
}

}  // namespace

bool ReadKeepRunning() {
  DWORD on = 1;
  DWORD size = sizeof(on);
  if (::RegGetValueW(HKEY_CURRENT_USER, kKey, kKeepRunning, RRF_RT_REG_DWORD,
                     nullptr, &on, &size) != ERROR_SUCCESS) {
    return true;
  }
  return on != 0;
}

void WriteKeepRunning(bool on) {
  const DWORD value = on ? 1 : 0;
  ::RegSetKeyValueW(HKEY_CURRENT_USER, kKey, kKeepRunning, REG_DWORD, &value,
                    sizeof(value));
}

bool StartsWithWindows() {
  if (::RegGetValueW(HKEY_CURRENT_USER, kRun, kName, RRF_RT_REG_SZ, nullptr,
                     nullptr, nullptr) != ERROR_SUCCESS) {
    return false;
  }
  // An odd first byte: switched off in Windows' settings or Task Manager.
  BYTE state[12] = {};
  DWORD size = sizeof(state);
  return ::RegGetValueW(HKEY_CURRENT_USER, kApproved, kName, RRF_RT_REG_BINARY,
                        nullptr, state, &size) != ERROR_SUCCESS ||
         (state[0] & 1) == 0;
}

void SetStartsWithWindows(bool on) {
  ::RegDeleteKeyValueW(HKEY_CURRENT_USER, kApproved, kName);
  if (!on) {
    ::RegDeleteKeyValueW(HKEY_CURRENT_USER, kRun, kName);
    return;
  }
  const std::wstring path = OwnPath();
  if (path.empty()) return;
  const std::string hidden = kHiddenArgument;
  const std::wstring command =
      L"\"" + path + L"\" " + std::wstring(hidden.begin(), hidden.end());
  ::RegSetKeyValueW(HKEY_CURRENT_USER, kRun, kName, REG_SZ, command.c_str(),
                    static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t)));
}

bool TrayIcon::Show(HWND window) {
  window_ = window;
  TaskbarCreated();
  if (icon_ == nullptr) {
    icon_ = static_cast<HICON>(::LoadImageW(
        ::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
        ::GetSystemMetrics(SM_CXSMICON), ::GetSystemMetrics(SM_CYSMICON), 0));
  }
  return added_ || Add();
}

bool TrayIcon::Add() {
  NOTIFYICONDATAW data{};
  data.cbSize = sizeof(data);
  data.hWnd = window_;
  data.uID = kIconId;
  data.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP | NIF_SHOWTIP;
  data.uCallbackMessage = kIconMessage;
  data.hIcon = icon_;
  ::lstrcpynW(data.szTip, L"Task Blocks", ARRAYSIZE(data.szTip));
  added_ = ::Shell_NotifyIconW(NIM_ADD, &data) != FALSE;
  if (added_) {
    data.uVersion = NOTIFYICON_VERSION_4;
    ::Shell_NotifyIconW(NIM_SETVERSION, &data);
  }
  return added_;
}

void TrayIcon::Hide() {
  if (added_) {
    NOTIFYICONDATAW data{};
    data.cbSize = sizeof(data);
    data.hWnd = window_;
    data.uID = kIconId;
    ::Shell_NotifyIconW(NIM_DELETE, &data);
  }
  added_ = false;
  window_ = nullptr;
  if (icon_ != nullptr) ::DestroyIcon(icon_);
  icon_ = nullptr;
}

bool TrayIcon::Handle(UINT message, WPARAM wparam, LPARAM lparam,
                      Choice* choice) {
  *choice = Choice::kNone;
  if (window_ == nullptr) return false;
  if (message == TaskbarCreated()) {
    added_ = false;
    Add();
    return false;
  }
  if (message != kIconMessage) return false;
  switch (LOWORD(lparam)) {
    case NIN_SELECT:
    case NIN_KEYSELECT:
      *choice = Choice::kOpen;
      break;
    case WM_CONTEXTMENU:
      *choice = Menu(GET_X_LPARAM(wparam), GET_Y_LPARAM(wparam));
      break;
  }
  return true;
}

TrayIcon::Choice TrayIcon::Menu(int x, int y) {
  HMENU menu = ::CreatePopupMenu();
  if (menu == nullptr) return Choice::kNone;
  const auto add = [menu](Choice choice, const wchar_t* text) {
    ::AppendMenuW(menu, MF_STRING, static_cast<UINT_PTR>(choice), text);
  };
  add(Choice::kOpen, L"&Open Task Blocks");
  add(Choice::kAdd, L"&Add a task");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  add(Choice::kQuit, L"&Quit Task Blocks");
  ::SetMenuDefaultItem(menu, static_cast<UINT>(Choice::kOpen), FALSE);
  // Or the menu stays when the user clicks somewhere else.
  HWND window = window_;
  ::SetForegroundWindow(window);
  const int picked = ::TrackPopupMenuEx(
      menu,
      TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON |
          (::GetSystemMetrics(SM_MENUDROPALIGNMENT) != 0 ? TPM_RIGHTALIGN
                                                         : TPM_LEFTALIGN),
      x, y, window, nullptr);
  ::PostMessageW(window, WM_NULL, 0, 0);
  ::DestroyMenu(menu);
  return static_cast<Choice>(picked);
}
