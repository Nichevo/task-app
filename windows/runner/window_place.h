#ifndef RUNNER_WINDOW_PLACE_H_
#define RUNNER_WINDOW_PLACE_H_

#include <windows.h>

// Item 124: the window opens where it was, and as big as it was, when the app
// was last used. Kept in the registry of this PC, so it never syncs.

// Puts the window, not shown yet, back in its last place, or in the middle of
// the main screen the first time. Returns true if it filled the screen.
bool RestoreWindowPlace(HWND window);

// Shows the window at the first frame. It can be on show by then: minimised by
// Window Dock or the user, or brought to the front by a second start (item 123).
// It is left like that, but fills the screen if |maximised|, or does so once it
// is brought up.
void ShowWindowInPlace(HWND window, bool maximised, bool minimised);

// Item 131: whether the window opens in its last place (on unless switched off).
void WriteReopen(bool on);

// Keeps the place the window has now.
void SaveWindowPlace(HWND window);

#endif  // RUNNER_WINDOW_PLACE_H_
