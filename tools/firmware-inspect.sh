#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (for 0.70.71, Dr.Essence's recording of 20:57), second round:
#  1. The status bar chip: the style its root view takes (StatusBar.Chip.RootView and its
#     parents) and the code that shows or hides the clock and the notification icons while a
#     chip shows, to place the chip with the dual status bar's two rows.
#  2. The tile editor's bottom sheet (Nothing's QSTilesBottomSheet and its controller): what a
#     tap and a scroll do to it, and its layout, for the list drawn over its header.
#  3. QSTileViewImpl.handleStateChanged in full: how a tile applies its colours, to repeat it
#     when the tile colour setting changes.
set -e
T=$1
bash tools/firmware-collect.sh "$T" fw
DEX=$(ls "$ANDROID_HOME"/build-tools/*/dexdump | sort -V | tail -1)
dump() { # dump <jar or apk>... -> dexdump text of every classes*.dex in them
  rm -rf dexout && mkdir -p dexout
  local i=0
  for f in "$@"; do
    i=$((i + 1))
    mkdir -p "dexout/$i" && unzip -oq "$f" 'classes*.dex' -d "dexout/$i"
  done
  for d in dexout/*/classes*.dex; do "$DEX" -d "$d"; done
}
APK=$(find fw -path '*com.android.systemui*' -name '*.apk' | head -1)
echo "System UI: $APK"
dump $(find fw -path '*com.android.systemui*' -name '*.apk') > systemui.txt
"$AAPT2" dump resources "$APK" > res.txt
python3 - "$APK" <<'PY'
import re, subprocess, sys, os
apk = sys.argv[1]
head = re.compile(r"^\s*[0-9a-f]+:\s+\|\[[0-9a-f]+\] (\S+)\.([^.:]+):(\S+)\s*$")
def methods(path):
    """Yields each method of a dexdump listing as [class, name, signature, lines]."""
    cur = None
    with open(path, errors="replace") as f:
        for line in f:
            line = line.rstrip("\n")
            m = head.match(line)
            if m:
                if cur is not None:
                    yield cur
                cur = [m.group(1), m.group(2), m.group(3), []]
            elif cur is not None and "|" in line:
                cur[3].append(line.split("|", 1)[1])
            elif cur is not None and line.strip() == "":
                yield cur
                cur = None
    if cur is not None:
        yield cur
def show(m, limit):
    print("=" * 20, m[0] + "." + m[1] + ":" + m[2], f"({len(m[3])} lines)")
    for l in m[3][:limit]:
        print("   ", l[:220])
    if len(m[3]) > limit:
        print("    ...", len(m[3]) - limit, "more lines")
def headers(path, want):
    """Prints the superclass and fields of every class whose name `want` accepts."""
    cur, fname = None, None
    with open(path, errors="replace") as f:
        for line in f:
            m = re.match(r"\s*Class descriptor\s*: 'L(.*);'", line)
            if m:
                name = m.group(1).replace("/", ".")
                cur = name if want(name) else None
                if cur:
                    print("-- class", cur)
                continue
            if cur is None:
                continue
            t = line.strip()
            if t.startswith("Direct methods") or t.startswith("Virtual methods"):
                cur = None
            elif t.startswith("Superclass") or t.startswith("Access flags"):
                print("   ", t)
            elif t.startswith("name") and "'" in t:
                fname = t.split("'")[1]
            elif t.startswith("type") and "'" in t and fname:
                print("    field", fname, t.split("'")[1])
                fname = None

print("== 1. The chip's root style, from the resource table")
style = False
for line in open("res.txt", errors="replace"):
    if re.match(r"\s*resource 0x[0-9a-f]{8} style/StatusBar\.Chip", line):
        style = True
        print("   ", line.rstrip())
        continue
    if style:
        if re.match(r"\s*resource 0x", line):
            style = False
        else:
            print("       ", line.rstrip()[:200])
print("== 1b. code that names the chips and the clock or the notification icons together")
for m in methods("systemui.txt"):
    body = " ".join(m[3])
    chipref = "ongoing_activity_chip_primary" in body or "OngoingActivityChip" in body
    other = (".clock:" in body or "R$id;.clock" in body or "notification_icon_area" in body
             or "ClockVisib" in body or "hideClock" in body or "showClock" in body)
    if chipref and other:
        show(m, 220)
print("== 2. The editor's bottom sheet")
sheet = lambda c: "QSTilesBottomSheet" in c
headers("systemui.txt", lambda c: sheet(c) and "$" not in c)
for m in methods("systemui.txt"):
    if sheet(m[0]) and m[1] not in ("<clinit>",) and not m[1].startswith("access$"):
        show(m, 130)
print("== 3. QSTileViewImpl.handleStateChanged and its colour helpers")
for m in methods("systemui.txt"):
    if m[0].endswith("qs.tileimpl.QSTileViewImpl") and m[1] in (
            "handleStateChanged", "animationsEnabled", "getLabelColorForState",
            "colorValuesHolder", "setIconColor"):
        show(m, 400)
res, entries, cur = {}, {}, None
for line in open("res.txt", errors="replace"):
    m = re.match(r"\s*resource (0x[0-9a-f]{8}) (\S+)", line)
    if m:
        cur = m.group(2)
        res[m.group(1)] = cur
        entries[cur] = []
        continue
    m = re.match(r"\s*\(([^)]*)\) (.*)", line)
    if m and cur:
        entries[cur].append((m.group(1), m.group(2).strip()))
print("== 4. Layouts of the bottom sheet")
def resolve(text):
    return re.sub(r"@(0x7f[0-9a-f]{6})", lambda m: "@" + res.get(m.group(1), m.group(1)), text)
lay = re.compile(r"layout/(.*bottom_sheet.*|.*tiles_sheet.*|nt_qs_customize.*|nt_qs_edit.*)$")
for name, vals in entries.items():
    if name.startswith("layout/") and lay.search(name):
        for cfg, val in vals:
            if "(file)" not in val:
                continue
            path = val.split("(file) ", 1)[1].split(" ")[0]
            print("=" * 20, name, "(" + (cfg or "default") + ")", path)
            out = subprocess.run([os.environ["AAPT2"], "dump", "xmltree", "--file", path, apk],
                                 capture_output=True, text=True).stdout
            for l in resolve(out).splitlines()[:200]:
                print("   ", l[:220])
PY
