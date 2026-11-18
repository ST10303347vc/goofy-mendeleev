from collections import deque
import ctypes
from ctypes import wintypes
import os
from pathlib import Path
from queue import Empty, Queue
import shutil
import subprocess
import sys
from threading import Thread
import time


def find_edge():
    executable = shutil.which("msedge.exe")
    if executable:
        return executable
    for variable in ("ProgramFiles(x86)", "ProgramFiles", "LOCALAPPDATA"):
        if folder := os.environ.get(variable):
            executable = Path(folder) / "Microsoft/Edge/Application/msedge.exe"
            if executable.is_file():
                return executable
    raise RuntimeError("Microsoft Edge is required to open the desktop window.")


def edge_window(pid):
    user32 = ctypes.windll.user32
    user32.GetWindowThreadProcessId.argtypes = (wintypes.HWND, ctypes.POINTER(wintypes.DWORD))
    user32.IsWindowVisible.argtypes = (wintypes.HWND,)
    user32.GetClassNameW.argtypes = (wintypes.HWND, wintypes.LPWSTR, ctypes.c_int)
    window_class = ctypes.create_unicode_buffer(64)
    found = None

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def inspect_window(window, _):
        nonlocal found
        owner = wintypes.DWORD()
        user32.GetWindowThreadProcessId(window, ctypes.byref(owner))
        if owner.value == pid and user32.IsWindowVisible(window):
            user32.GetClassNameW(window, window_class, len(window_class))
            if window_class.value == "Chrome_WidgetWin_1":
                found = window
                return False
        return True

    user32.EnumWindows(inspect_window, 0)
    return found


def wait_for_server(backend, diagnostics, recent):
    ready = Queue()
    Thread(target=lambda: ready.put(backend.stdout.readline()), daemon=True).start()
    try:
        line = ready.get(timeout=30)
    except Empty:
        raise RuntimeError("The local server did not start within 30 seconds.") from None
    if not line.startswith("READY "):
        diagnostics.join(timeout=1)
        message = "".join(recent.copy()).strip()
        raise RuntimeError(message or "The local server stopped before it was ready.")
    return int(line.split()[1])


def relay_server_errors(output, recent):
    for line in output:
        recent.append(line)
        sys.stderr.write(line)


def wait_for_window(browser, backend):
    # Edge may keep its process alive after closing the last window.
    deadline = time.monotonic() + 30
    opened = False
    while browser.poll() is None:
        if backend.poll() is not None:
            raise RuntimeError("The local server stopped while the desktop window was open.")
        visible = edge_window(browser.pid) is not None
        if opened and not visible:
            return
        opened = opened or visible
        if not opened and time.monotonic() >= deadline:
            break
        time.sleep(0.2)
    if not opened:
        raise RuntimeError("Microsoft Edge did not open the desktop window.")


def run():
    edge = find_edge()
    profile = Path(".build/windows/edge-profile").resolve()
    server_args = sys.argv[1:]
    if not any(arg == "--port" or arg.startswith("--port=") for arg in server_args):
        # Keep this profile's origin stable, including when the browser launcher uses port 8000.
        server_args = ["--port", "18765", *server_args]
    backend = subprocess.Popen(
        [sys.executable, "-m", "backend.server", "--managed", *server_args],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        text=True, encoding="utf-8", errors="replace",
        env={**os.environ, "PYTHONIOENCODING": "utf-8"},
    )
    browser = None
    try:
        recent = deque(maxlen=8)
        diagnostics = Thread(target=relay_server_errors, args=(backend.stderr, recent), daemon=True)
        diagnostics.start()
        port = wait_for_server(backend, diagnostics, recent)
        browser = subprocess.Popen([
            edge, f"--user-data-dir={profile}", "--no-first-run",
            "--no-default-browser-check", "--disable-background-mode",
            f"--app=http://localhost:{port}/?desktop=windows",
        ])
        wait_for_window(browser, backend)
    finally:
        backend.stdin.close()
        try:
            backend.wait(timeout=5)
        except subprocess.TimeoutExpired:
            backend.kill()
            backend.wait()
        if browser is not None and browser.poll() is None:
            # Allow Edge to finish normal profile writes as the window closes.
            try:
                browser.wait(timeout=3)
            except subprocess.TimeoutExpired:
                browser.terminate()
                browser.wait()


if __name__ == "__main__":
    try:
        run()
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as error:
        print(f"Goofy Mendeleev: {error}", file=sys.stderr)
        if os.environ.get("GOOFY_SHOW_LAUNCH_ERROR") == "1":
            ctypes.windll.user32.MessageBoxW(None, str(error), "Goofy Mendeleev", 0x10)
        sys.exit(1)
