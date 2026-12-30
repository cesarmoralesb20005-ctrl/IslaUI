#!/usr/bin/env python3
# Datos del equipo para la ventana "Acerca de este equipo" (no necesita permisos de administrador).
import glob, json, math, os, re, subprocess

def read(p):
    try:
        with open(p) as f:
            return f.read().strip()
    except Exception:
        return ""

def run(*a):
    try:
        return subprocess.run(a, capture_output=True, text=True, timeout=4, env=dict(os.environ, LC_ALL="C")).stdout
    except Exception:
        return ""

def nearest_up(v, sizes):
    for s in sizes:
        if v <= s * 1.02:
            return s
    return math.ceil(v)

d = {}
vendor = read("/sys/class/dmi/id/sys_vendor").replace("ASUSTeK COMPUTER INC.", "ASUS")
model = read("/sys/class/dmi/id/product_name").split("_")[0].strip()
if vendor and not model.lower().startswith(vendor.lower()):
    model = (vendor + " " + model).strip()
d["model"] = model or "Este equipo"
d["host"] = os.uname().nodename

m = re.search(r"^model name\s*:\s*(.+)$", read("/proc/cpuinfo"), re.M)
cpu = m.group(1) if m else ""
d["cpu"] = re.sub(r"\((R|TM)\)|\bCPU\b|\s+@.*$|\s+with .*Graphics$", "", cpu).strip()
freqs = [int(read(p) or 0) for p in glob.glob("/sys/devices/system/cpu/cpu[0-9]*/cpufreq/cpuinfo_max_freq")]
d["ghz"] = "%.1f GHz" % (max(freqs) / 1e6) if freqs and max(freqs) else ""
d["threads"] = os.cpu_count() or 0

cores = set()
for t in glob.glob("/sys/devices/system/cpu/cpu[0-9]*/topology"):
    cores.add((read(t + "/physical_package_id"), read(t + "/core_id")))
d["cores"] = len(cores) if len(cores) > 1 else (os.cpu_count() or 0)

m = re.search(r"MemTotal:\s+(\d+)", read("/proc/meminfo"))
d["ram"] = "%d GB" % nearest_up(int(m.group(1)) / 1048576, [2, 4, 8, 12, 16, 24, 32, 40, 48, 64, 96, 128]) if m else ""

# tipo y velocidad de la memoria: systemd los publica en udev, sin permisos de administrador
props = dict(l[3:].split("=", 1) for l in run("udevadm", "info", "-p", "/sys/devices/virtual/dmi/id").splitlines()
             if l.startswith("E: ") and "=" in l)
def mem(field):
    for k in sorted(props):
        if re.match(r"MEMORY_DEVICE_\d+_" + field + "$", k) and props[k] not in ("", "Unknown", "Other", "0"):
            return props[k]
    return ""
d["ramtype"] = mem("TYPE")
speed = mem("CONFIGURED_SPEED_MTS") or mem("SPEED_MTS")
d["ramspeed"] = speed + " MT/s" if speed else ""

def size_label(n):
    gb = n / 1e9
    for s, label in ((128, "128 GB"), (256, "256 GB"), (512, "512 GB"), (1024, "1 TB"), (2048, "2 TB"), (4096, "4 TB"), (8192, "8 TB")):
        if gb <= s * 1.03:
            return label
    return "%d GB" % gb

disks = []
try:
    for b in json.loads(run("lsblk", "-J", "-b", "-d", "-o", "NAME,SIZE,TYPE,RM,MODEL"))["blockdevices"]:
        if b["type"] == "disk" and b["rm"] in (False, "0", 0) and not b["name"].startswith("zram") and int(b["size"]):
            name = " ".join((b.get("model") or "").replace("_", " ").split())
            label = size_label(int(b["size"]))
            if re.match(r"MZ", name):
                name = "Samsung " + name
            if not re.search(r"\d\s?[GT]B\b", name):
                name = (name + " " + label).strip()
            disks.append(name)
except Exception:
    pass
d["disk"] = " + ".join(disks)
try:
    st = os.statvfs(os.path.expanduser("~"))
    d["free"] = "%d GB libres" % (st.f_bavail * st.f_frsize / 1e9)
except Exception:
    d["free"] = ""

gpus = []
for line in run("lspci").splitlines():
    m = re.search(r"(VGA compatible|3D|Display) controller: (.+)", line)
    if m:
        g = re.sub(r"\s*\(rev .*\)$", "", m.group(2))
        br = re.findall(r"\[([^\]]+)\]", g)
        short = br[-1] if br else g.replace("Intel Corporation", "Intel").replace("NVIDIA Corporation", "NVIDIA")
        gpus.append(short.replace("Advanced Micro Devices, Inc.", "AMD").strip())
d["gpu"] = " + ".join(gpus)

m = re.search(r'^PRETTY_NAME="?([^"\n]+)', read("/etc/os-release"), re.M)
d["os"] = re.sub(r"\s*\(.*\)$", "", m.group(1)).replace(" Linux", "") if m else "Linux"
m = re.search(r"(\d+\.\d+(\.\d+)?)", run("plasmashell", "--version"))
d["plasma"] = m.group(1) if m else ""
d["kernel"] = os.uname().release.split("-")[0]

def parse_edid(paths):
    for p in paths:
        try:
            with open(p, "rb") as f:
                e = f.read()
            if len(e) < 128:
                continue
            oled = b"ATNA" in e
            w = e[66] | ((e[68] & 0xf0) << 4)
            h = e[67] | ((e[68] & 0x0f) << 8)
            inches = "%.1f″" % (math.hypot(w, h) / 25.4) if (w and h) else ""
            name = ""
            for off in (54, 72, 90, 108):
                blk = e[off:off + 18]
                if blk[:4] == b"\x00\x00\x00\xfc":
                    name = blk[5:18].decode("ascii", "ignore").strip()
                    break
            return name, inches, oled
        except Exception:
            pass
    return "", "", False

chassis = read("/sys/class/dmi/id/chassis_type")
ctype = int(chassis) if chassis.isdigit() else -1
has_batt = bool(glob.glob("/sys/class/power_supply/BAT*"))
has_edp = bool(glob.glob("/sys/class/drm/*eDP*"))
if ctype in (8, 9, 10, 11, 14, 30, 31, 32):
    form = "laptop"
elif ctype == 13:
    form = "aio"
elif ctype in (3, 4, 5, 6, 7, 15, 16, 17, 23, 24, 34, 35, 36):
    form = "desktop"
elif has_batt or has_edp:
    form = "laptop"
else:
    form = "desktop"
d["form"] = form
d["laptop"] = form == "laptop"

d["screen"] = d["panel"] = ""
primary_out = ""
try:
    outs = [o for o in json.loads(run("kscreen-doctor", "-j"))["outputs"] if o.get("enabled") and o.get("connected", True)]
    if form == "laptop":
        outs.sort(key=lambda o: (not str(o.get("name", "")).startswith("eDP"), o.get("priority", 99)))
    else:
        outs.sort(key=lambda o: o.get("priority", 99))
    primary_out = outs[0].get("name", "")
    for md in outs[0]["modes"]:
        if str(md["id"]) == str(outs[0]["currentModeId"]):
            d["screen"] = "%d × %d a %d Hz" % (md["size"]["width"], md["size"]["height"], round(md["refreshRate"]))
except Exception:
    pass

if form == "laptop":
    _, inches, panel_oled = parse_edid(sorted(glob.glob("/sys/class/drm/*eDP*/edid")))
    names = read("/sys/class/dmi/id/product_name") + read("/sys/class/dmi/id/product_family") + os.uname().nodename
    kind = "OLED" if panel_oled or "OLED" in names.upper() else ""
    d["panel"] = " ".join(x for x in (kind, inches) if x)
else:
    edid_paths = glob.glob("/sys/class/drm/card*-" + primary_out + "/edid") if primary_out else []
    mon_name, inches, _ = parse_edid(edid_paths or sorted(glob.glob("/sys/class/drm/card*-*/edid")))
    d["panel"] = " · ".join(x for x in (mon_name, inches) if x) or "Monitor externo"

d["battery"] = d["health"] = ""
for b in sorted(glob.glob("/sys/class/power_supply/BAT*")):
    full, design = read(b + "/energy_full"), read(b + "/energy_full_design")
    if design:
        d["battery"] = "%d Wh" % round(int(design) / 1e6)
    else:
        full, design = read(b + "/charge_full"), read(b + "/charge_full_design")
        volt = read(b + "/voltage_min_design")
        if design and volt:
            d["battery"] = "%d Wh" % round(int(design) * int(volt) / 1e12)
    if full and design and int(design):
        d["health"] = "salud %d %%" % min(100, round(100 * int(full) / int(design)))
    break

photo = os.path.expanduser("~/.config/dynamic-island/equipo.png")
d["photo"] = photo if os.path.exists(photo) else ""
try:
    with open(os.path.expanduser("~/.config/islaui/botones")) as f:
        d["botones"] = f.read().strip()
except OSError:
    d["botones"] = "izquierda"
texto = json.dumps(d)
try:      # para enseñarlo al instante la próxima vez
    os.makedirs(os.path.expanduser("~/.cache/islaui"), exist_ok=True)
    with open(os.path.expanduser("~/.cache/islaui/equipo.json"), "w") as f:
        f.write(texto + "\n")
except OSError:
    pass
print(texto)
