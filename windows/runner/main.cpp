#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <string>
#include <vector>

#include "background.h"
#include "flutter_window.h"
#include "single_instance.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  // Item 123: only one copy runs. A second start (from Window Dock, a shortcut
  // or a link) hands what it was given to the copy that is running and ends,
  // so two copies never save over each other's tasks.json.
  HANDLE instance_mutex = ::CreateMutexW(nullptr, TRUE, kInstanceName);
  if (instance_mutex != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS &&
      HandOverToRunningCopy(instance_mutex, command_line_arguments)) {
    ::CloseHandle(instance_mutex);
    return EXIT_SUCCESS;
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  // Ticked on Window Dock while Task Blocks wasn't running: start minimised.
  // Started by Windows (item 131): only the icon by the clock.
  bool start_minimised = false;
  bool start_hidden = false;
  for (const std::string& arg : command_line_arguments) {
    if (arg.rfind("taskblocks://done", 0) == 0) start_minimised = true;
    if (arg == kHiddenArgument) start_hidden = true;
  }

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  window.set_start_minimised(start_minimised);
  window.set_start_hidden(start_hidden);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Task Blocks", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);
  MarkAsRunningCopy(window.GetHandle());

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  if (instance_mutex != nullptr) ::CloseHandle(instance_mutex);
  return EXIT_SUCCESS;
}
