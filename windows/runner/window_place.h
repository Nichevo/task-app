#ifndef RUNNER_WINDOW_PLACE_H_
#define RUNNER_WINDOW_PLACE_H_

#include <windows.h>

// Item 124: the window opens where it was, and as big as it was, when the app
// was last used. Kept in the registry of this PC, so it never syncs.

// Puts the window, not shown yet, back in its last place, or in the middle of
// the main screen the first time. Returns true if it filled the screen.
bool RestoreWindowPlace(HWND window);

// Shows the window for the first time.
void ShowWindowInPlace(HWND window, bool maximised);

// Keeps the place the window has now.
void SaveWindowPlace(HWND window);

#endif  // RUNNER_WINDOW_PLACE_H_
