import ctypes
import os
import shutil
import sys
from ctypes import wintypes
from threading import Lock


class MemoryStatus(ctypes.Structure):
    _fields_ = [
        ("length", wintypes.DWORD),
        ("memory_load", wintypes.DWORD),
        ("total_physical", ctypes.c_uint64),
        ("available_physical", ctypes.c_uint64),
        ("total_page_file", ctypes.c_uint64),
        ("available_page_file", ctypes.c_uint64),
        ("total_virtual", ctypes.c_uint64),
        ("available_virtual", ctypes.c_uint64),
        ("available_extended_virtual", ctypes.c_uint64),
    ]


if sys.platform == "win32":
    kernel32 = ctypes.WinDLL("kernel32")
    get_memory_status = kernel32.GlobalMemoryStatusEx
    get_memory_status.argtypes = [ctypes.POINTER(MemoryStatus)]
    get_memory_status.restype = wintypes.BOOL

    get_system_times = kernel32.GetSystemTimes
    get_system_times.argtypes = [ctypes.POINTER(wintypes.FILETIME)] * 3
    get_system_times.restype = wintypes.BOOL

    get_processor_group_count = kernel32.GetActiveProcessorGroupCount
    get_processor_group_count.argtypes = []
    get_processor_group_count.restype = wintypes.WORD
    cpu_covers_system = get_processor_group_count() == 1


def _disk_usage():
    drive = os.environ.get("SystemDrive") or os.path.splitdrive(os.environ.get("SystemRoot", ""))[0]
    if not drive:
        return None

    try:
        usage = shutil.disk_usage(drive + "\\")
    except OSError:
        return None

    if not usage.total:
        return None
    return {
        "drive": drive.upper(),
        "total_bytes": usage.total,
        "free_bytes": usage.free,
        "used_percent": round(100 * usage.used / usage.total, 1),
    }


def _memory_usage():
    status = MemoryStatus(length=ctypes.sizeof(MemoryStatus))
    if not get_memory_status(ctypes.byref(status)):
        return None
    return {
        "total_bytes": status.total_physical,
        "available_bytes": status.available_physical,
        "used_percent": status.memory_load,
    }


def _filetime_ticks(value):
    return (value.dwHighDateTime << 32) | value.dwLowDateTime


cpu_sample_lock = Lock()
last_cpu_sample = None


def _cpu_usage():
    global last_cpu_sample

    # GetSystemTimes only covers the calling thread's group on multi-group systems.
    if not cpu_covers_system:
        return None

    with cpu_sample_lock:
        idle, kernel, user = (wintypes.FILETIME() for _ in range(3))
        if not get_system_times(ctypes.byref(idle), ctypes.byref(kernel), ctypes.byref(user)):
            return None

        idle_ticks = _filetime_ticks(idle)
        total_ticks = _filetime_ticks(kernel) + _filetime_ticks(user)
        previous_sample = last_cpu_sample
        last_cpu_sample = idle_ticks, total_ticks

    if previous_sample is None:
        return None

    idle_delta = idle_ticks - previous_sample[0]
    total_delta = total_ticks - previous_sample[1]
    if total_delta <= 0 or not 0 <= idle_delta <= total_delta:
        return None
    return {"used_percent": round(100 * (total_delta - idle_delta) / total_delta, 1)}


def windows_health():
    disk = memory = cpu = None
    if sys.platform == "win32":
        disk = _disk_usage()
        memory = _memory_usage()
        cpu = _cpu_usage()

    return {
        "available": any(metric is not None for metric in (disk, memory, cpu)),
        "disk": disk,
        "memory": memory,
        "cpu": cpu,
    }
