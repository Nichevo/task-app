#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>

#include <memory>
#include <string>
#include <vector>

#include "background.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

  // Item 123: show the window minimised and without taking the focus when it
  // first appears (started by a tick on Window Dock).
  void set_start_minimised(bool value) { start_minimised_ = value; }

  // Item 131: show only the icon by the clock (started by Windows).
  void set_start_hidden(bool value) { start_hidden_ = value; }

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

  // Item 123: passes taskblocks: addresses from a second start to Dart.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> links_;

  // Addresses kept until Dart says it is listening.
  std::vector<std::string> pending_links_;
  bool links_ready_ = false;

  bool start_minimised_ = false;

  // The window is closing, so a second start has to start as usual.
  bool closing_ = false;

  // Handles a second start's arguments (WM_COPYDATA).
  void TakeHandOver(HWND hwnd, const std::vector<std::string>& args);
  void SendLink(const std::string& link);

  // Whether the window filled the screen when the app was last used.
  bool maximised_ = false;

  // Item 131: the icon by the clock, there while closing the window leaves the
  // app running, or while the app was started without its window.
  TrayIcon tray_;
  bool keep_running_ = true;

  // Started without its window, which hasn't been asked for since.
  bool start_hidden_ = false;
  bool first_frame_ = false;

  // Picked Quit: closing the window closes the app.
  bool quitting_ = false;

  // Brings the window up in front, from the icon, a reminder or a second start.
  void ComeUp(HWND hwnd);

  // Closes the window but not the app. Returns false if there is no icon to
  // get it back with.
  bool GoToTray(HWND hwnd);

  // Item 133: puts formatted text ("html" and "text") on the clipboard.
  bool Copy(const flutter::EncodableValue* what);

  // What the app asks about running in the background. Returns false if the
  // call isn't about that.
  bool HandleBackgroundCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      flutter::MethodResult<flutter::EncodableValue>* result);
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
