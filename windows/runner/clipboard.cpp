#include "clipboard.h"

#include <cstring>

namespace {

// Gives |bytes| to the clipboard, which owns them after that.
bool Put(UINT format, const void* bytes, size_t size) {
  HGLOBAL memory = ::GlobalAlloc(GMEM_MOVEABLE, size);
  if (memory == nullptr) return false;
  void* place = ::GlobalLock(memory);
  if (place != nullptr) {
    std::memcpy(place, bytes, size);
    ::GlobalUnlock(memory);
    if (::SetClipboardData(format, memory) != nullptr) return true;
  }
  ::GlobalFree(memory);
  return false;
}

std::wstring Utf16(const std::string& text) {
  if (text.empty()) return std::wstring();
  const int size = static_cast<int>(text.size());
  const int length =
      ::MultiByteToWideChar(CP_UTF8, 0, text.data(), size, nullptr, 0);
  std::wstring wide(static_cast<size_t>(length), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, text.data(), size, &wide[0], length);
  return wide;
}

}  // namespace

bool CopyFormatted(HWND window, const std::vector<uint8_t>& html,
                   const std::string& text) {
  const UINT html_format = ::RegisterClipboardFormatW(L"HTML Format");
  if (html_format == 0) return false;
  // Another program can hold the clipboard for a moment.
  bool open = false;
  for (int i = 0; i < 10 && !open; ++i) {
    if (i > 0) ::Sleep(20);
    open = ::OpenClipboard(window) != FALSE;
  }
  if (!open) return false;
  ::EmptyClipboard();
  const std::wstring wide = Utf16(text);
  bool done = Put(CF_UNICODETEXT, wide.c_str(),
                  (wide.size() + 1) * sizeof(wchar_t));
  if (done) {
    // Read as a text that ends with a zero.
    std::vector<uint8_t> page(html);
    page.push_back(0);
    done = Put(html_format, page.data(), page.size());
  }
  ::CloseClipboard();
  return done;
}
