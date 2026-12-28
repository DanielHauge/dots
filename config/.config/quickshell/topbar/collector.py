#!/usr/bin/env python3
"""Sample Linux counters and sensors; write one JSON object per line."""

import ctypes
import json
import math
import os
from pathlib import Path
import sys
import time


def text(path):
    try:
        return path.read_text().strip()
    except OSError:
        return ""


def counter_delta(previous, current):
    if not previous or not current or len(previous) != len(current):
        return None
    delta = tuple(new - old for old, new in zip(previous, current))
    return delta if min(delta) >= 0 else None


class Nvidia:
    """Use the first NVIDIA GPU, retrying discovery without requiring NVML."""

    class Utilization(ctypes.Structure):
        _fields_ = [("gpu", ctypes.c_uint), ("memory", ctypes.c_uint)]

    def __init__(self):
        self.lib = None
        self.handle = None
        self.name = None
        self.initialized = False
        self.retry_at = 0

    def close(self):
        if self.initialized:
            self.lib.nvmlShutdown()
        self.initialized = False
        self.handle = self.name = None

    def discover(self):
        if self.lib is None:
            try:
                lib = ctypes.CDLL("libnvidia-ml.so.1")
                lib.nvmlInit_v2.argtypes = lib.nvmlShutdown.argtypes = []
                lib.nvmlDeviceGetHandleByIndex_v2.argtypes = [
                    ctypes.c_uint, ctypes.POINTER(ctypes.c_void_p)]
                lib.nvmlDeviceGetName.argtypes = [
                    ctypes.c_void_p, ctypes.POINTER(ctypes.c_char), ctypes.c_uint]
                lib.nvmlDeviceGetUtilizationRates.argtypes = [
                    ctypes.c_void_p, ctypes.POINTER(self.Utilization)]
                self.lib = lib
            except (OSError, AttributeError):
                return
        if self.lib.nvmlInit_v2() != 0:
            return
        self.initialized = True
        handle = ctypes.c_void_p()
        if self.lib.nvmlDeviceGetHandleByIndex_v2(0, ctypes.byref(handle)) != 0:
            self.close()
            return
        self.handle = handle
        name = ctypes.create_string_buffer(96)
        if self.lib.nvmlDeviceGetName(handle, name, len(name)) == 0:
            self.name = name.value.decode(errors="replace") or None

    def sample(self, now):
        if self.handle is None and now >= self.retry_at:
            self.retry_at = now + 10
            self.discover()
        if self.handle is not None:
            utilization = self.Utilization()
            result = self.lib.nvmlDeviceGetUtilizationRates(
                self.handle, ctypes.byref(utilization))
            if result == 0:
                return utilization.gpu, self.name
            if result != 3:  # NVML_ERROR_NOT_SUPPORTED: still report the name.
                self.close()
                self.retry_at = now + 10
        return None, self.name


class Collector:
    def __init__(self, proc=Path("/proc"), sysfs=Path("/sys"), env=None, gpu=None):
        self.proc, self.sysfs = proc, sysfs
        env = os.environ if env is None else env
        self.interface = env.get("DOTS_TOPBAR_INTERFACE", "").strip()
        self.disk_override = tuple(dict.fromkeys(env.get("DOTS_TOPBAR_DISKS", "").split()))
        try:
            capacity = float(env.get("DOTS_TOPBAR_LINK_MBPS", "")) * 125_000
        except ValueError:
            capacity = 0
        self.link_capacity = capacity if 0 < capacity < math.inf else None
        self.gpu = Nvidia() if gpu is None else gpu
        self.previous_time = self.previous_cpu = self.previous_net = self.previous_disks = None
        self.peak = 0
        self.sensors_at = -math.inf

    def cpu(self):
        first = text(self.proc / "stat").partition("\n")[0].split()
        current = None
        if first and first[0] == "cpu" and len(first) >= 9:
            # user/nice already include guest/guest_nice: don't sum them twice.
            current = tuple(map(int, first[1:9]))
        delta = counter_delta(self.previous_cpu, current)
        self.previous_cpu = current
        if delta and sum(delta):
            total = sum(delta)
            return 100 * (total - delta[3] - delta[4]) / total
        return None

    def memory(self):
        values = {}
        for line in text(self.proc / "meminfo").splitlines():
            key, _, value = line.partition(":")
            if key in ("MemTotal", "MemAvailable") and value.strip():
                values[key] = int(value.split()[0]) * 1024
        total, available = values.get("MemTotal"), values.get("MemAvailable")
        percent = None
        if total and available is not None and 0 <= available <= total:
            percent = 100 * (total - available) / total
        return percent, total, available

    def default_interfaces(self):
        routes = []
        for line in text(self.proc / "net/route").splitlines():
            fields = line.split()
            if len(fields) >= 8 and fields[1] == fields[7] == "00000000":
                flags = int(fields[3], 16)
                if flags & 1 and not flags & 0x200:  # UP, not REJECT
                    routes.append((int(fields[6]), 0, fields[0]))
        for line in text(self.proc / "net/ipv6_route").splitlines():
            fields = line.split()
            if len(fields) >= 10 and fields[0] == fields[2] == "0" * 32 and fields[1] == fields[3] == "00":
                flags = int(fields[8], 16)
                if flags & 1 and not flags & 0x200:
                    routes.append((int(fields[5], 16), 1, fields[9]))
        # Lowest metric first, IPv4 wins ties, and an interface is only sampled once.
        return dict.fromkeys(name for _, _, name in sorted(routes))

    def network(self, elapsed):
        counters = {}
        for line in text(self.proc / "net/dev").splitlines():
            name, sep, values = line.rpartition(":")
            fields = values.split()
            if sep and len(fields) >= 16:
                counters[name.strip()] = (int(fields[0]), int(fields[8]))

        current = None
        for name in (self.interface,) if self.interface else self.default_interfaces():
            if name not in counters or (name == "lo" and not self.interface):
                continue
            path = self.sysfs / "class/net" / name
            if text(path / "carrier") == "0" or text(path / "operstate") in (
                    "down", "notpresent", "lowerlayerdown", "dormant", "testing"):
                continue
            identity = (name, text(path / "ifindex"), text(path / "carrier_changes"))
            current = identity, counters[name]
            break

        previous, self.previous_net = self.previous_net, current
        if current is None:
            self.peak = 0
            return None, None, None, None
        if not previous or previous[0] != identity:
            self.peak = 0
            return name, None, None, None
        delta = counter_delta(previous[1], current[1])
        if not delta or elapsed <= 0:
            self.peak = 0
            return name, None, None, None
        download, upload = (value / elapsed for value in delta)
        capacity = self.link_capacity
        if capacity is None:
            speed = text(path / "speed")
            capacity = int(speed) * 125_000 if speed.isdecimal() else 0
        # Shared duplex reference: recent per-direction peak with a 30 s half-life.
        # One percent of link speed gives a meaningful scale even before a burst.
        self.peak = max(download, upload, self.peak * 2 ** (-elapsed / 30))
        return name, download, upload, max(self.peak, capacity / 100) or None

    def disk_rates(self, elapsed):
        stats = {}
        for line in text(self.proc / "diskstats").splitlines():
            fields = line.split()
            if len(fields) >= 10:
                stats[fields[2]] = (tuple(fields[:2]), (int(fields[5]), int(fields[9])))

        if self.disk_override:
            names = [name for name in self.disk_override if name in stats]
        else:
            names = []
            virtual = (self.sysfs / "devices/virtual").resolve()
            for path in sorted((self.sysfs / "block").glob("*")):
                if (path.name in stats and not path.name.startswith(("zram", "loop", "dm-"))
                        and path.exists() and virtual not in path.resolve().parents
                        and not (path / "partition").exists()
                        and not any((path / "slaves").glob("*"))):
                    names.append(path.name)
        current = {}
        for name in names:
            device, counters = stats[name]
            sequence = text(self.sysfs / "class/block" / name / "diskseq")
            current[(name, device, sequence)] = counters
        previous, self.previous_disks = self.previous_disks, current
        if (not current or previous is None or current.keys() != previous.keys()
                or elapsed <= 0 or (self.disk_override and len(names) != len(self.disk_override))):
            return names, None, None
        deltas = [counter_delta(previous[key], counters) for key, counters in current.items()]
        if any(delta is None for delta in deltas):
            return names, None, None
        read, write = (512 * sum(values) / elapsed for values in zip(*deltas))
        return names, read, write

    def discover_sensors(self):
        self.thermometers = []
        for hwmon in (self.sysfs / "class/hwmon").glob("hwmon*"):
            driver = text(hwmon / "name")
            if driver not in ("coretemp", "k10temp", "zenpower", "cpu_thermal", "cpu-thermal", "x86_pkg_temp"):
                continue
            inputs = sorted(hwmon.glob("temp*_input"))
            labels = {path: text(path.with_name(path.name.replace("_input", "_label")))
                      for path in inputs}
            if driver == "coretemp":
                groups = [[path for path in inputs if labels[path].startswith("Package id ")], inputs]
            elif driver in ("k10temp", "zenpower"):
                groups = [[path for path in inputs if labels[path] == label]
                          for label in ("Tdie", "Tctl", "")]  # Avoid CCD readings for package temp.
            else:
                groups = [inputs]
            self.thermometers.append(groups)
        self.policies = sorted((self.sysfs / "devices/system/cpu/cpufreq").glob("policy*"))

    def sensors(self, now):
        if now >= self.sensors_at:
            self.sensors_at = now + 5
            self.discover_sensors()
        temperatures = []
        for groups in self.thermometers:
            for group in groups:
                values = [int(value) / 1000 for path in group
                          if (value := text(path)).lstrip("-").isdecimal()]
                if values:
                    temperatures.append(max(values))
                    break
        frequencies = []
        for policy in self.policies:
            for attr in ("cpuinfo_cur_freq", "scaling_cur_freq"):
                value = text(policy / attr)
                if value.isdecimal() and int(value) > 0:
                    frequencies.append(int(value) / 1000)
                    break
        if not frequencies:
            for line in text(self.proc / "cpuinfo").splitlines():
                key, _, value = line.partition(":")
                if key.strip() == "cpu MHz":
                    try:
                        mhz = float(value)
                    except ValueError:
                        continue
                    if 0 < mhz < math.inf:
                        frequencies.append(mhz)
        return max(temperatures, default=None), sum(frequencies) / len(frequencies) if frequencies else None

    def sample(self, now):
        elapsed = 0 if self.previous_time is None else now - self.previous_time
        self.previous_time = now
        discontinuity = elapsed < 0 or elapsed > 5
        if discontinuity:
            self.previous_cpu = self.previous_net = self.previous_disks = None
            self.peak = 0
        cpu = self.cpu()
        memory, total, available = self.memory()
        network, download, upload, scale = self.network(elapsed)
        disks, read, write = self.disk_rates(elapsed)
        temperature, frequency = self.sensors(now)
        gpu, gpu_name = self.gpu.sample(now)
        frame = dict(cpu=cpu, memory=memory, memory_total=total, memory_available=available,
                     gpu=gpu, gpu_name=gpu_name, temperature=temperature, frequency=frequency,
                     network=network, download=download, upload=upload, network_scale=scale,
                     disks=disks, read=read, write=write)
        if discontinuity:
            frame["reset_history"] = True
        return frame


def main():
    collector = Collector()

    def clock():
        return time.clock_gettime(time.CLOCK_BOOTTIME)

    try:
        while True:
            start = clock()
            print(json.dumps(collector.sample(start), allow_nan=False), flush=True)
            time.sleep(max(0, 1 - (clock() - start)))
    except BrokenPipeError:
        # Don't retry flushing the broken stream during interpreter shutdown.
        with open(os.devnull, "w") as sink:
            os.dup2(sink.fileno(), sys.stdout.fileno())
    except KeyboardInterrupt:
        pass
    finally:
        collector.gpu.close()


if __name__ == "__main__":
    main()
