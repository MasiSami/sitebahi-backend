#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <wchar.h>
#include <wctype.h>

#include <string>

#include "flutter_window.h"
#include "utils.h"

namespace {

// SITEBAHI keeps its books in one SQLite file. Two copies of the app open at
// once are two independent caches over that one file: money entered in one
// window does not appear in the other, each shows totals the other has already
// changed, and the user has no way to tell which window is telling the truth.
// SQLite's own locking keeps the file intact, so nothing is corrupted — but a
// site owner reading two different figures for the same day cannot trust either.
//
// So: one instance per logged-in user. A second launch hands over to the window
// that is already open and quits.
//
// The mutex is created in the Local\ namespace, which is per session, so a
// second Windows user signed in at the same time still gets their own instance
// with their own database under their own profile.
constexpr wchar_t kSingleInstanceMutex[] = L"Local\\SITEBAHI.SingleInstance";

// The window class Flutter's runner template registers. Every Flutter desktop
// app shares this name, so it is not enough on its own to identify ours — the
// owning process is checked as well.
constexpr wchar_t kFlutterWindowClass[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

// The window title is deliberately NOT used to find the running copy. A title
// is presentation: it can be localised or changed from Dart at any time, and a
// lookup that quietly stops matching would leave the second instance unable to
// find the first — which is worse than having no guard at all, because the user
// would see the app refuse to start with no window to hand over to.
std::wstring ExecutableNameOf(DWORD process_id) {
  HANDLE process =
      ::OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, process_id);
  if (process == nullptr) {
    return std::wstring();
  }
  wchar_t path[MAX_PATH] = {};
  DWORD length = MAX_PATH;
  std::wstring name;
  if (::QueryFullProcessImageNameW(process, 0, path, &length)) {
    std::wstring full(path, length);
    const size_t slash = full.find_last_of(L'\\');
    name = slash == std::wstring::npos ? full : full.substr(slash + 1);
    for (wchar_t& c : name) {
      c = static_cast<wchar_t>(::towlower(c));
    }
  }
  ::CloseHandle(process);
  return name;
}

BOOL CALLBACK FindRunningWindow(HWND window, LPARAM out) {
  wchar_t class_name[256] = {};
  if (::GetClassNameW(window, class_name, 256) == 0) {
    return TRUE;
  }
  if (::wcscmp(class_name, kFlutterWindowClass) != 0) {
    return TRUE;
  }
  DWORD process_id = 0;
  ::GetWindowThreadProcessId(window, &process_id);
  if (process_id == 0 || process_id == ::GetCurrentProcessId()) {
    return TRUE;
  }
  if (ExecutableNameOf(process_id) != L"sitebahi.exe") {
    return TRUE;
  }
  *reinterpret_cast<HWND*>(out) = window;
  return FALSE;  // stop, this is the one
}

// Brings the copy that is already running to the front.
//
// SetForegroundWindow is refused when the calling process is not the foreground
// one — which is exactly the case here — so the window is restored and raised
// first, and then asked for the foreground. If Windows still declines, the
// taskbar button flashes instead: not ideal, but the user is looking at their
// own app either way, and no second window appears.
void HandOverTo(HWND window) {
  if (::IsIconic(window)) {
    ::ShowWindow(window, SW_RESTORE);
  }
  ::SetWindowPos(window, HWND_TOP, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
  ::SetForegroundWindow(window);
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Held for the life of the process on purpose: Windows releases it when this
  // process ends, however it ends, so a crash cannot leave the app unable to
  // start again. A stale lock file would.
  HANDLE single_instance =
      ::CreateMutexW(nullptr, TRUE, kSingleInstanceMutex);
  if (single_instance != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND running = nullptr;
    ::EnumWindows(FindRunningWindow, reinterpret_cast<LPARAM>(&running));
    if (running != nullptr) {
      HandOverTo(running);
    }
    ::CloseHandle(single_instance);
    return EXIT_SUCCESS;
  }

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

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"SITEBAHI", origin, size)) {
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
