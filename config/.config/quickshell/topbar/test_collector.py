import ctypes
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, patch

from collector import Collector, Nvidia


class CollectorTest(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.gpu = Mock()
        self.gpu.sample.return_value = (None, None)
        self.collector = self.new_collector()

    def new_collector(self, **env):
        return Collector(self.root / "proc", self.root / "sys", env=env, gpu=self.gpu)

    def file(self, name, contents):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(str(contents))

    def net(self, **interfaces):
        lines = [f"{name}: {down} 0 0 0 0 0 0 0 {up} 0 0 0 0 0 0 0"
                 for name, (down, up) in interfaces.items()]
        self.file("proc/net/dev", "\n".join(lines))

    def disk(self, *devices):
        lines = [f"{major} {minor} {name} 0 0 {read} 0 0 0 {write} 0 0"
                 for name, major, minor, read, write in devices]
        self.file("proc/diskstats", "\n".join(lines))

    def test_missing_and_memory(self):
        self.assertEqual(self.collector.sample(0), dict.fromkeys((
            "cpu", "memory", "gpu", "temperature", "frequency", "memory_total", "memory_available",
            "gpu_name", "network", "download", "upload", "network_scale", "read", "write")) | {"disks": []})
        self.file("proc/meminfo", "MemTotal: 1024 kB\nMemFree: 64 kB\nMemAvailable: 256 kB")
        data = self.collector.sample(1)
        self.assertEqual((data["memory"], data["memory_total"], data["memory_available"]),
                         (75, 1024 * 1024, 256 * 1024))
        self.file("proc/meminfo", "MemTotal: 1024 kB\nMemFree: 64 kB")
        self.assertIsNone(self.collector.sample(2)["memory"])

    def test_cpu_busy_iowait_guest_idle_and_reset(self):
        values = ["100 10 20 100 50 0 2 0 50 0", "120 10 20 160 60 0 12 0 69 0",
                  "120 10 20 260 60 0 12 0 69 0", "1 0 1 1 1 0 0 0 0 0"]
        for now, (value, wanted) in enumerate(zip(values, (None, 30, 0, None))):
            self.file("proc/stat", f"cpu {value}\ncpu0 {value}")
            self.assertEqual(self.collector.sample(now)["cpu"], wanted)

    def test_routes_select_single_connected_interface_and_rebaseline(self):
        zero = "0" * 32
        self.file("proc/net/route", "Iface Destination Gateway Flags RefCnt Use Metric Mask\n"
                  "wlan0 00000000 00000000 0003 0 0 10 00000000\n"
                  "eth0 00000000 00000000 0003 0 0 100 00000000\n"
                  "eth0 00000000 00000000 0003 0 0 100 00000000")
        self.file("proc/net/ipv6_route", f"{zero} 00 {zero} 00 {zero} 00000010 0 0 00000201 reject0\n"
                  f"{zero} 00 {zero} 00 {zero} 00000064 0 0 00000001 eth0\n"
                  f"{zero} 00 {zero} 00 {zero} 00000065 0 0 00000001 eth1")
        self.file("sys/class/net/wlan0/carrier", 0)
        self.net(eth0=(10, 20), eth1=(1, 1), wlan0=(4, 4), reject0=(1, 1))
        first = self.collector.sample(10)
        self.assertEqual((first["network"], first["download"]), ("eth0", None))
        self.net(eth0=(70, 50), eth1=(1001, 1001), wlan0=(4, 4), reject0=(1001, 1001))
        data = self.collector.sample(12)
        self.assertEqual((data["download"], data["upload"], data["network_scale"]), (30, 15, 30))
        self.file("sys/class/net/eth0/operstate", "lowerlayerdown")
        data = self.collector.sample(13)
        self.assertEqual((data["network"], data["download"], data["network_scale"]), ("eth1", None, None))
        self.file("sys/class/net/eth1/carrier_changes", 2)
        self.assertIsNone(self.collector.sample(14)["download"])
        self.assertEqual(self.collector.sample(15)["download"], 0)
        self.net(eth1=(10, 1001))
        self.assertIsNone(self.collector.sample(16)["upload"])

    def test_network_override_and_scale_decay(self):
        collector = self.new_collector(DOTS_TOPBAR_INTERFACE=" usb0 ", DOTS_TOPBAR_LINK_MBPS="8")
        self.file("sys/class/net/usb0/speed", 1000)
        self.net(usb0=(0, 0))
        collector.sample(0)
        self.net(usb0=(40000, 50))
        second = collector.sample(1)
        self.assertEqual(second["network_scale"], 40000)
        for now in range(6, 32, 5):
            decay = collector.sample(now)
        self.assertNotIn("reset_history", decay)  # Exactly five seconds is still valid.
        self.assertAlmostEqual(decay["network_scale"], 20000)
        for now in range(36, 92, 5):
            idle = collector.sample(now)
        self.assertEqual((idle["download"], idle["network_scale"]), (0, 10000))
        self.net(eth0=(10, 20))
        self.assertIsNone(collector.sample(92)["network"])

        collector = self.new_collector(DOTS_TOPBAR_INTERFACE="usb0", DOTS_TOPBAR_LINK_MBPS="NaN")
        self.net(usb0=(1, 1))
        collector.sample(0)
        self.assertEqual(collector.sample(1)["network_scale"], 1250000)

    def test_suspend_or_reversed_clock_resets_history_and_rate_baselines(self):
        for gap_end in (61, 0):
            with self.subTest(gap_end=gap_end):
                collector = self.new_collector(DOTS_TOPBAR_INTERFACE="eth0", DOTS_TOPBAR_DISKS="sda")

                def sample(now, busy, idle, download, upload, read, write):
                    self.file("proc/stat", f"cpu {busy} 0 0 {idle} 0 0 0 0")
                    self.net(eth0=(download, upload))
                    self.disk(("sda", 8, 0, read, write))
                    return collector.sample(now)

                sample(0, 0, 0, 0, 0, 0, 0)
                before = sample(1, 50, 50, 10000, 50, 2, 4)
                self.assertEqual(before["network_scale"], 10000)
                self.assertNotIn("reset_history", before)
                self.file("proc/meminfo", "MemTotal: 1024 kB\nMemAvailable: 512 kB")
                self.gpu.sample.return_value = (10, "Test GPU")
                after = sample(gap_end, 100, 100, 12000, 100, 4, 8)
                self.assertIs(after["reset_history"], True)
                for key in ("cpu", "download", "upload", "network_scale", "read", "write"):
                    self.assertIsNone(after[key], key)
                self.assertEqual((after["network"], after["disks"], after["memory"], after["gpu"]),
                                 ("eth0", ["sda"], 50, 10))
                recovered = sample(gap_end + 2, 125, 175, 12100, 120, 6, 12)
                self.assertNotIn("reset_history", recovered)
                self.assertEqual(tuple(recovered[key] for key in
                                       ("cpu", "download", "upload", "network_scale", "read", "write")),
                                 (25, 50, 10, 50, 512, 1024))

    def test_disks_auto_detection_rates_and_topology_changes(self):
        for name in ("sda", "sda1", "nvme0n1", "zram0", "loop0", "dm-0", "md0"):
            self.file(f"sys/block/{name}/stat", "")
        self.file("sys/block/sda1/partition", 1)
        self.file("sys/block/md0/slaves/sda", "")
        self.file("sys/devices/virtual/block/ram0/stat", "")
        (self.root / "sys/block/ram0").symlink_to("../devices/virtual/block/ram0")
        skipped = [(name, 8, 1, 1000, 1000)
                   for name in ("sda1", "zram0", "loop0", "dm-0", "md0", "ram0")]
        self.disk(("sda", 8, 0, 100, 10), ("nvme0n1", 259, 0, 5, 10), *skipped)
        data = self.collector.sample(0)
        self.assertEqual((data["disks"], data["read"]), (["nvme0n1", "sda"], None))
        self.disk(("sda", 8, 0, 103, 10), ("nvme0n1", 259, 0, 8, 11), *skipped)
        data = self.collector.sample(2)
        self.assertEqual((data["read"], data["write"]), (1536, 256))
        self.assertEqual(self.collector.sample(3)["read"], 0)
        self.disk(("sda", 8, 0, 10, 11), ("nvme0n1", 259, 0, 12, 12), *skipped)
        self.assertIsNone(self.collector.sample(4)["read"])
        self.disk(("sda", 8, 0, 10, 11), *skipped)
        data = self.collector.sample(5)
        self.assertEqual((data["disks"], data["write"]), (["sda"], None))
        self.assertEqual(self.collector.sample(6)["write"], 0)
        self.file("sys/class/block/sda/diskseq", 10)
        self.disk(("sda", 8, 0, 110, 211))
        self.assertIsNone(self.collector.sample(7)["write"])

    def test_disk_override_deduplicates_and_requires_all_devices(self):
        collector = self.new_collector(DOTS_TOPBAR_DISKS=" sda1\t sda1  sdb ")
        self.disk(("sda1", 8, 1, 3, 10))
        self.assertEqual(collector.sample(0)["disks"], ["sda1"])
        self.assertIsNone(collector.sample(1)["read"])
        self.disk(("sda1", 8, 1, 6, 10), ("sdb", 8, 16, 5, 0))
        self.assertIsNone(collector.sample(2)["read"])
        self.disk(("sda1", 8, 1, 6, 20), ("sdb", 8, 16, 15, 0))
        data = collector.sample(4)
        self.assertEqual((data["disks"], data["read"], data["write"]), (["sda1", "sdb"], 2560, 2560))

    def test_cpu_sensors_preference_rediscovery_and_fallback(self):
        hwmon = "sys/class/hwmon"
        self.file(f"{hwmon}/hwmon0/name", "nvme")
        self.file(f"{hwmon}/hwmon0/temp1_input", 88000)
        self.file(f"{hwmon}/hwmon1/name", "coretemp")
        self.file(f"{hwmon}/hwmon1/temp1_input", 42500)
        self.file(f"{hwmon}/hwmon1/temp1_label", "Package id 0")
        self.file(f"{hwmon}/hwmon1/temp2_input", 57000)
        self.file(f"{hwmon}/hwmon1/temp2_label", "Core 0")
        policy = "sys/devices/system/cpu/cpufreq/policy0"
        self.file(f"{policy}/scaling_cur_freq", 2300000)
        self.file(f"{policy}/cpuinfo_cur_freq", 2200000)
        self.file("proc/cpuinfo", "cpu MHz : 1800.5\ncpu MHz : 2000.5")
        data = self.collector.sample(0)
        self.assertEqual((data["temperature"], data["frequency"]), (42.5, 2200))

        self.file(f"{hwmon}/hwmon2/name", "k10temp")
        self.file(f"{hwmon}/hwmon2/temp1_input", 90000)
        self.file(f"{hwmon}/hwmon2/temp1_label", "Tctl")
        self.file(f"{hwmon}/hwmon2/temp2_input", 60000)
        self.file(f"{hwmon}/hwmon2/temp2_label", "Tdie")
        self.file(f"{policy}/cpuinfo_cur_freq", "")
        data = self.collector.sample(4)
        self.assertEqual((data["temperature"], data["frequency"]), (42.5, 2300))
        self.file(f"{policy}/scaling_cur_freq", "")
        data = self.collector.sample(5)
        self.assertEqual((data["temperature"], data["frequency"]), (60, 1900.5))


class NvidiaTest(unittest.TestCase):
    @patch("collector.ctypes.CDLL")
    def test_optional_nvml_retry_and_gpu_loss(self, load):
        lib = Mock()
        lib.nvmlInit_v2.return_value = 0

        def handle(_index, result):
            ctypes.cast(result, ctypes.POINTER(ctypes.c_void_p))[0] = 123
            return 0

        def name(_handle, result, _size):
            result.value = b"NVIDIA test GPU"
            return 0

        def utilization(_handle, result):
            ctypes.cast(result, ctypes.POINTER(Nvidia.Utilization))[0].gpu = 37
            return 0

        lib.nvmlDeviceGetHandleByIndex_v2.side_effect = handle
        lib.nvmlDeviceGetName.side_effect = name
        lib.nvmlDeviceGetUtilizationRates.side_effect = [0, 3, 15, 0]
        load.side_effect = [OSError, lib]
        gpu = Nvidia()
        self.addCleanup(gpu.close)
        self.assertEqual(gpu.sample(0), (None, None))
        self.assertEqual(gpu.sample(9), (None, None))
        load.assert_called_once_with("libnvidia-ml.so.1")
        self.assertEqual(gpu.sample(10), (0, "NVIDIA test GPU"))
        self.assertEqual(gpu.sample(11), (None, "NVIDIA test GPU"))
        self.assertEqual(gpu.sample(12), (None, None))
        self.assertEqual(gpu.sample(21), (None, None))
        lib.nvmlDeviceGetUtilizationRates.side_effect = utilization
        self.assertEqual(gpu.sample(22), (37, "NVIDIA test GPU"))
        lib.nvmlShutdown.assert_called_once()


if __name__ == "__main__":
    unittest.main()
