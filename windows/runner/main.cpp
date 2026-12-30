#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <string>
#include <thread>

#include "flutter_window.h"
#include "utils.h"

namespace {

// Majarra opens this program inside its own window: --inside=<that window>.
HWND HostFrom(const wchar_t* command_line) {
  const std::wstring line(command_line);
  const std::wstring name = L"--inside=";
  const size_t at = line.find(name);
  if (at == std::wstring::npos) {
    return nullptr;
  }
  const HWND host = reinterpret_cast<HWND>(static_cast<uintptr_t>(
      ::wcstoull(line.c_str() + at + name.size(), nullptr, 10)));
  return ::IsWindow(host) ? host : nullptr;
}

// The window of the copy that is running, on its own or inside another one.
HWND Running() {
  if (HWND alone = ::FindWindowW(L"ZABONAK_WINDOW", nullptr)) {
    return alone;
  }
  HWND found = nullptr;
  ::EnumWindows(
      [](HWND window, LPARAM result) -> BOOL {
        HWND inside =
            ::FindWindowExW(window, nullptr, L"ZABONAK_WINDOW", nullptr);
        if (inside) {
          *reinterpret_cast<HWND*>(result) = window;
        }
        return inside == nullptr;
      },
      reinterpret_cast<LPARAM>(&found));
  return found;
}

// Goes when the host goes, however it went.
void LeaveWith(HWND host) {
  DWORD process_id = 0;
  ::GetWindowThreadProcessId(host, &process_id);
  HANDLE process = ::OpenProcess(SYNCHRONIZE, FALSE, process_id);
  if (!process) {
    return;
  }
  const DWORD here = ::GetCurrentThreadId();
  std::thread([process, here] {
    ::WaitForSingleObject(process, INFINITE);
    ::PostThreadMessageW(here, WM_QUIT, 0, 0);
    ::Sleep(5000);
    ::TerminateProcess(::GetCurrentProcess(), 0);
  }).detach();
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // One copy at a time: two would fight over the same linked WhatsApp. The
  // installer waits for this name to go as well.
  ::CreateMutexW(nullptr, FALSE, L"ZabonakRunning");
  if (::GetLastError() == ERROR_ALREADY_EXISTS) {
    if (HWND other = Running()) {
      ::ShowWindow(other, ::IsIconic(other) ? SW_RESTORE : SW_SHOW);
      ::SetForegroundWindow(other);
    }
    return EXIT_SUCCESS;
  }

  // Edge puts pages that nobody sees to sleep. Ours has to go on hearing of new
  // messages behind other windows.
  ::SetEnvironmentVariableW(
      L"WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS",
      L"--disable-background-timer-throttling "
      L"--disable-renderer-backgrounding "
      L"--disable-backgrounding-occluded-windows "
      L"--disable-features=IntensiveWakeUpThrottling,"
      L"CalculateNativeWinOcclusion");

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  const HWND host = HostFrom(command_line);
  if (host) {
    LeaveWith(host);
  }

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"\u0632\u0628\u0648\u0646\u0643", origin, size, host)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
