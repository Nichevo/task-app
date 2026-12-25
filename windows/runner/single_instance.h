#ifndef RUNNER_SINGLE_INSTANCE_H_
#define RUNNER_SINGLE_INSTANCE_H_

#include <windows.h>

#include <string>
#include <vector>

// Item 123: keeps one copy of Task Blocks running. The name is used for the
// mutex and for a property on the running copy's window. A debug build has a
// name of its own, so it can be tried beside the installed one.
#ifdef _DEBUG
constexpr wchar_t kInstanceName[] = L"TaskBlocks.Instance.Debug";
#else
constexpr wchar_t kInstanceName[] = L"TaskBlocks.Instance";
#endif

// Marks the WM_COPYDATA message that carries a second start's arguments.
constexpr ULONG_PTR kHandOverId = 0x54424C4B;  // "TBLK"

// Marks |window| as the running copy's window.
void MarkAsRunningCopy(HWND window);

// Takes the mark off again, once |window| is closing: a second start then waits
// for this copy to end and starts as usual, instead of handing over to it.
void UnmarkRunningCopy(HWND window);

// Finds the running copy's window (waiting a few seconds if it is still
// starting), lets it come to the front, and sends it |args|, one per line.
// Returns false when that copy ended meanwhile (it was just being closed): this
// one then owns |instance_mutex| and should start as usual.
bool HandOverToRunningCopy(HANDLE instance_mutex,
                           const std::vector<std::string>& args);

// The arguments from a WM_COPYDATA sent by HandOverToRunningCopy.
std::vector<std::string> ReadHandOver(const COPYDATASTRUCT* data);

// Shows |window| in front, also when it was minimised or hidden.
void BringToFront(HWND window);

#endif  // RUNNER_SINGLE_INSTANCE_H_
