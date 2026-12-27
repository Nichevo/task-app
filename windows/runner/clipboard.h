#ifndef RUNNER_CLIPBOARD_H_
#define RUNNER_CLIPBOARD_H_

#include <windows.h>

#include <cstdint>
#include <string>
#include <vector>

// Item 133: puts formatted text on the clipboard, which Flutter's own clipboard
// can't. |html| is in the form of the "HTML Format" of the clipboard (the app
// writes its header, see clipboardHtml in lib/summary_export.dart), |text| is
// the same as plain text in UTF-8. Returns false when another program keeps the
// clipboard for itself.
bool CopyFormatted(HWND window, const std::vector<uint8_t>& html,
                   const std::string& text);

#endif  // RUNNER_CLIPBOARD_H_
