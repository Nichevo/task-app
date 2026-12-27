#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>

#include "clipboard.h"
#include "flutter/generated_plugin_registrant.h"
#include "single_instance.h"
#include "window_place.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  maximised_ = RestoreWindowPlace(GetHandle());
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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  links_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "app.taskblocks/windows",
      &flutter::StandardMethodCodec::GetInstance());
  links_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "ready") {
          links_ready_ = true;
          std::vector<std::string> waiting;
          waiting.swap(pending_links_);
          for (const std::string& link : waiting) SendLink(link);
          result->Success();
        } else if (call.method_name() == "copy") {
          result->Success(flutter::EncodableValue(Copy(call.arguments())));
        } else if (!HandleBackgroundCall(call, result.get())) {
          result->NotImplemented();
        }
      });

  keep_running_ = ReadKeepRunning();
  if (keep_running_ || start_hidden_) tray_.Show(GetHandle());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    first_frame_ = true;
    if (!start_hidden_) {
      ShowWindowInPlace(GetHandle(), maximised_, start_minimised_);
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::SendLink(const std::string& link) {
  if (!links_ready_ || !links_) {
    pending_links_.push_back(link);
    return;
  }
  links_->InvokeMethod("link", std::make_unique<flutter::EncodableValue>(link));
}

void FlutterWindow::ComeUp(HWND hwnd) {
  if (start_hidden_) {
    start_hidden_ = false;
    if (first_frame_) ShowWindowInPlace(hwnd, maximised_, false);
  }
  BringToFront(hwnd);
  if (flutter_controller_) flutter_controller_->ForceRedraw();
}

bool FlutterWindow::GoToTray(HWND hwnd) {
  if (!tray_.Show(hwnd)) return false;
  SaveWindowPlace(hwnd);
  ::ShowWindow(hwnd, SW_HIDE);
  if (links_) links_->InvokeMethod("hidden", nullptr);
  return true;
}

bool FlutterWindow::Copy(const flutter::EncodableValue* what) {
  const auto* map =
      what == nullptr ? nullptr : std::get_if<flutter::EncodableMap>(what);
  if (map == nullptr) return false;
  const auto html = map->find(flutter::EncodableValue("html"));
  const auto text = map->find(flutter::EncodableValue("text"));
  if (html == map->end() || text == map->end()) return false;
  const auto* bytes = std::get_if<std::vector<uint8_t>>(&html->second);
  const auto* words = std::get_if<std::string>(&text->second);
  return bytes != nullptr && words != nullptr &&
         CopyFormatted(GetHandle(), *bytes, *words);
}

bool FlutterWindow::HandleBackgroundCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    flutter::MethodResult<flutter::EncodableValue>* result) {
  const std::string& method = call.method_name();
  if (method == "background") {
    result->Success(flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue("keepRunning"),
         flutter::EncodableValue(keep_running_)},
        {flutter::EncodableValue("withWindows"),
         flutter::EncodableValue(StartsWithWindows())},
    }));
    return true;
  }
  if (method == "front") {
    ComeUp(GetHandle());
    result->Success();
    return true;
  }
  const bool* on = call.arguments() == nullptr
                       ? nullptr
                       : std::get_if<bool>(call.arguments());
  if (on == nullptr) return false;
  if (method == "keepRunning") {
    keep_running_ = *on;
    WriteKeepRunning(*on);
    if (*on) {
      tray_.Show(GetHandle());
    } else if (::IsWindowVisible(GetHandle())) {
      tray_.Hide();
    }
  } else if (method == "withWindows") {
    SetStartsWithWindows(*on);
  } else if (method == "reopen") {
    WriteReopen(*on);
  } else {
    return false;
  }
  result->Success();
  return true;
}

void FlutterWindow::TakeHandOver(HWND hwnd,
                                 const std::vector<std::string>& args) {
  std::string link;
  bool hidden = false;
  for (const std::string& arg : args) {
    if (link.empty() && arg.rfind("taskblocks:", 0) == 0) link = arg;
    if (arg == kHiddenArgument) hidden = true;
  }
  // A tick on Window Dock leaves the window where it is; anything else (a
  // task to open, or just starting the app again) brings it to the front, but
  // not when Windows starts it and it is running already.
  if (link.rfind("taskblocks://done", 0) != 0 && !hidden) ComeUp(hwnd);
  if (!link.empty()) SendLink(link);
}

void FlutterWindow::OnDestroy() {
  tray_.Hide();
  links_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Item 131: closing the window leaves the app running by the clock.
  if (message == WM_CLOSE && keep_running_ && !quitting_ && !closing_ &&
      GoToTray(hwnd)) {
    return 0;
  }
  TrayIcon::Choice choice;
  if (tray_.Handle(message, wparam, lparam, &choice)) {
    switch (choice) {
      case TrayIcon::Choice::kOpen:
        ComeUp(hwnd);
        break;
      case TrayIcon::Choice::kAdd:
        ComeUp(hwnd);
        SendLink("taskblocks://add");
        break;
      case TrayIcon::Choice::kQuit:
        quitting_ = true;
        ::PostMessage(hwnd, WM_CLOSE, 0, 0);
        break;
      case TrayIcon::Choice::kNone:
        break;
    }
    return 0;
  }

  // Item 124: the window's place is kept when it is moved or resized by hand,
  // when it closes, and when Windows shuts down.
  if (message == WM_EXITSIZEMOVE || message == WM_CLOSE ||
      (message == WM_ENDSESSION && wparam)) {
    SaveWindowPlace(hwnd);
  }

  // Item 123: started again just after closing it, the app must open again
  // rather than hand over to the copy that is on its way out.
  if (message == WM_CLOSE || message == WM_DESTROY) {
    closing_ = true;
    UnmarkRunningCopy(hwnd);
  }

  // Item 123: a second start of the app handing over what it was given.
  if (message == WM_COPYDATA) {
    auto* data = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
    if (data != nullptr && data->dwData == kHandOverId) {
      if (closing_) return FALSE;
      TakeHandOver(hwnd, ReadHandOver(data));
      return TRUE;
    }
  }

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
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
