#include "single_instance.h"

namespace {

BOOL CALLBACK FindRunningCopy(HWND window, LPARAM found) {
  if (::GetPropW(window, kInstanceName) != nullptr) {
    *reinterpret_cast<HWND*>(found) = window;
    return FALSE;
  }
  return TRUE;
}

}  // namespace

void MarkAsRunningCopy(HWND window) {
  if (window != nullptr) {
    ::SetPropW(window, kInstanceName, reinterpret_cast<HANDLE>(1));
  }
}

bool HandOverToRunningCopy(HANDLE instance_mutex,
                           const std::vector<std::string>& args) {
  HWND target = nullptr;
  // The running copy may have only just started and not made its window yet, or
  // be closing, in which case Windows passes the mutex on to this one.
  for (int i = 0; i < 100 && target == nullptr; i++) {
    ::EnumWindows(FindRunningCopy, reinterpret_cast<LPARAM>(&target));
    if (target != nullptr) break;
    const DWORD wait = ::WaitForSingleObject(instance_mutex, 100);
    if (wait == WAIT_OBJECT_0 || wait == WAIT_ABANDONED) return false;
  }
  // Still nothing: never start a second copy beside one that is running.
  if (target == nullptr) return true;

  // This start came from the user, so it may pass on the right to come to the
  // front.
  DWORD process = 0;
  ::GetWindowThreadProcessId(target, &process);
  if (process != 0) ::AllowSetForegroundWindow(process);

  std::string payload;
  for (size_t i = 0; i < args.size(); i++) {
    if (i > 0) payload += '\n';
    payload += args[i];
  }
  COPYDATASTRUCT data;
  data.dwData = kHandOverId;
  data.cbData = static_cast<DWORD>(payload.size());
  data.lpData = payload.data();
  DWORD_PTR result = 0;
  ::SendMessageTimeoutW(target, WM_COPYDATA, 0,
                        reinterpret_cast<LPARAM>(&data), SMTO_ABORTIFHUNG,
                        5000, &result);
  return true;
}

std::vector<std::string> ReadHandOver(const COPYDATASTRUCT* data) {
  std::vector<std::string> args;
  if (data == nullptr || data->lpData == nullptr || data->cbData == 0) {
    return args;
  }
  const std::string payload(static_cast<const char*>(data->lpData),
                            data->cbData);
  size_t start = 0;
  while (start <= payload.size()) {
    size_t end = payload.find('\n', start);
    if (end == std::string::npos) end = payload.size();
    if (end > start) args.push_back(payload.substr(start, end - start));
    start = end + 1;
  }
  return args;
}

void BringToFront(HWND window) {
  if (!::IsWindowVisible(window)) ::ShowWindow(window, SW_SHOW);
  if (::IsIconic(window)) ::ShowWindow(window, SW_RESTORE);
  ::SetForegroundWindow(window);
}
