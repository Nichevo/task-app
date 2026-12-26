#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>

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
        } else {
          result->NotImplemented();
        }
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    ShowWindowInPlace(GetHandle(), maximised_, start_minimised_);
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

void FlutterWindow::TakeHandOver(HWND hwnd,
                                 const std::vector<std::string>& args) {
  std::string link;
  for (const std::string& arg : args) {
    if (arg.rfind("taskblocks:", 0) == 0) {
      link = arg;
      break;
    }
  }
  // A tick on Window Dock leaves the window where it is; anything else (a
  // task to open, or just starting the app again) brings it to the front.
  if (link.rfind("taskblocks://done", 0) != 0) BringToFront(hwnd);
  if (!link.empty()) SendLink(link);
}

void FlutterWindow::OnDestroy() {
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
