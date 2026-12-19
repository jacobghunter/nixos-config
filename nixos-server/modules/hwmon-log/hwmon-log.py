"""Append temps, fan speed and CPU power to a daily CSV every few seconds.

Every line is fsynced, so after a hard freeze the file ends at the last sample
before it - journald only syncs every few minutes and loses exactly that part.
Sensors are found by hwmon name each start, since hwmonN numbering can shift.
"""

import datetime
import glob
import os
import time

LOG_DIR = os.environ["LOGS_DIRECTORY"]
INTERVAL = float(os.environ.get("INTERVAL_SECONDS", "5"))
RAPL = "/sys/class/powercap/intel-rapl:0"

COLUMNS = [
    "time",
    "cpu_pkg_c",  # coretemp package
    "cpu_core_max_c",  # hottest core
    "board_cpu_c",  # Dell's own CPU sensor (dell_ddv)
    "ambient_c",
    "memory_c",
    "nvme_c",
    "cpu_fan_rpm",
    "cpu_pkg_w",  # RAPL package power over the interval
    "cpu_mhz_avg",
    "load1",
    "mem_avail_mb",
]


def read(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return None


def hwmon(name):
    for d in glob.glob("/sys/class/hwmon/hwmon*"):
        if read(f"{d}/name") == name:
            return d
    return None


def labelled(dev, kind, label):
    """Path of the <kind>N_input whose <kind>N_label is `label`."""
    for lab in glob.glob(f"{dev}/{kind}*_label") if dev else []:
        if read(lab) == label:
            return lab.replace("_label", "_input")
    return None


def milli(path):
    v = read(path) if path else None
    return f"{int(v) / 1000:.0f}" if v not in (None, "") else ""


def main():
    coretemp, ddv, nvme = hwmon("coretemp"), hwmon("dell_ddv"), hwmon("nvme")
    pkg = labelled(coretemp, "temp", "Package id 0")
    cores = [
        lab.replace("_label", "_input")
        for lab in glob.glob(f"{coretemp}/temp*_label" if coretemp else "")
        if (read(lab) or "").startswith("Core")
    ]
    board_cpu = labelled(ddv, "temp", "CPU")
    ambient = labelled(ddv, "temp", "Ambient")
    memory = labelled(ddv, "temp", "Memory")
    fan = labelled(ddv, "fan", "CPU Fan")
    nvme_t = labelled(nvme, "temp", "Composite")
    freqs = glob.glob("/sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq")
    e_max = int(read(f"{RAPL}/max_energy_range_uj") or 0)

    last_e, last_t = read(f"{RAPL}/energy_uj"), time.monotonic()
    out, day = None, None
    while True:
        time.sleep(INTERVAL)
        now = datetime.datetime.now().astimezone()

        e, t = read(f"{RAPL}/energy_uj"), time.monotonic()
        watts = ""
        if e and last_e:
            delta = int(e) - int(last_e)
            if delta < 0:  # counter wrapped
                delta += e_max
            watts = f"{delta / 1e6 / (t - last_t):.1f}"
        last_e, last_t = e, t

        core_temps = [int(v) for v in (read(c) for c in cores if c) if v]
        mhz = [int(v) for v in (read(f) for f in freqs) if v]
        meminfo = dict(line.split(":", 1) for line in read("/proc/meminfo").splitlines())
        row = [
            now.isoformat(timespec="seconds"),
            milli(pkg),
            f"{max(core_temps) / 1000:.0f}" if core_temps else "",
            milli(board_cpu),
            milli(ambient),
            milli(memory),
            milli(nvme_t),
            read(fan) if fan else "",
            watts,
            f"{sum(mhz) / len(mhz) / 1000:.0f}" if mhz else "",
            read("/proc/loadavg").split()[0],
            str(int(meminfo["MemAvailable"].split()[0]) // 1024),
        ]

        if now.date() != day:  # new file each day, header if it's new
            if out:
                out.close()
            day = now.date()
            path = f"{LOG_DIR}/{day}.csv"
            fresh = not os.path.exists(path)
            out = open(path, "a")
            if fresh:
                out.write(",".join(COLUMNS) + "\n")
        out.write(",".join(row) + "\n")
        out.flush()
        os.fsync(out.fileno())


main()
