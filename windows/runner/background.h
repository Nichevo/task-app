#ifndef RUNNER_BACKGROUND_H_
#define RUNNER_BACKGROUND_H_

#include <windows.h>

#include <shellapi.h>

// Item 131: Task Blocks can go on running without its window, so it can remind
// you. It then has an icon by the clock. The choices are kept in the registry
// of this PC, as they are needed before the app itself has loaded.

// Given to the exe when Windows starts it: only the icon by the clock shows.
constexpr char kHiddenArgument[] = "--hidden";

// Closing the window leaves the app running. On unless switched off.
bool ReadKeepRunning();
void WriteKeepRunning(bool on);

// Whether Windows starts the app when the user signs in. It can be switched off
// in Windows' own settings too, which leaves the entry and marks it as off.
bool StartsWithWindows();
void SetStartsWithWindows(bool on);

// The icon by the clock.
class TrayIcon {
 public:
  enum class Choice { kNone, kOpen, kAdd, kQuit };

  ~TrayIcon() { Hide(); }

  // Puts the icon there for |window|, whose messages have to go to Handle.
  // Returns false when there is no taskbar to put it on (yet: it is added once
  // there is one).
  bool Show(HWND window);
  void Hide();

  // Takes the messages that are about the icon; |choice| is what the user
  // picked. Returns false for every other message.
  bool Handle(UINT message, WPARAM wparam, LPARAM lparam, Choice* choice);

 private:
  bool Add();
  Choice Menu(int x, int y);

  HWND window_ = nullptr;
  HICON icon_ = nullptr;
  bool added_ = false;
};

#endif  // RUNNER_BACKGROUND_H_
