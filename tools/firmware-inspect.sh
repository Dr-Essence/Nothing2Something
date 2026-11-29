#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (for 0.70.71, Dr.Essence's recording of 20:57):
#  1. The status bar's activity chip (a timer, a recording, a call): how Nothing's System UI
#     sizes it (ChipBackgroundContainer and whoever sets its maxHeightFetcher), its layout and
#     its dimens, for the chip that reaches the dual status bar's second row.
#  2. The quick settings editor: NTCustomizeTileView and the editor around its list of tiles
#     (classes, layouts, any clipping set), for the list drawn over its header while the tiles
#     are green or amber.
#  3. QSTileViewImpl: how a tile sets its colours on a state change, so a new tile colour can
#     be applied at once.
#  4. The quick settings footer (the edit button) in landscape, where Nothing's split shade
#     shows none: the footer classes and their layouts, portrait and landscape.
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

chip = lambda c: ("ChipBackgroundContainer" in c or "OngoingActivityChip" in c
                  or ".statusbar.chips." in c or "ChipChronometer" in c
                  or "OngoingCallController" in c)
editor = lambda c: "ustomiz" in c and (".qs." in c or "qs.customize" in c)
tile = lambda c: c.endswith("qs.tileimpl.QSTileViewImpl") or c.endswith("qs.tileimpl.QSIconViewImpl")
footer = lambda c: ".qs." in c and ("Footer" in c or "EditButton" in c)

print("== 1. The activity chip: classes")
headers("systemui.txt", lambda c: chip(c) and "$" not in c)
print("== 1b. its methods: ChipBackgroundContainer in full, the rest listed")
callers = []
for m in methods("systemui.txt"):
    if "ChipBackgroundContainer" in m[0]:
        show(m, 60)
    elif chip(m[0]) and "$" not in m[0]:
        print("   method", m[0] + "." + m[1] + ":" + m[2], len(m[3]), "lines")
    if any("MaxHeightFetcher" in l or "maxHeightFetcher" in l for l in m[3]) and "ChipBackgroundContainer" not in m[0]:
        callers.append(m)
print("== 1c. who sets or reads the chip's maxHeightFetcher")
lambdas = set()
for m in callers:
    show(m, 160)
    for l in m[3]:
        for n in re.findall(r"new-instance v\d+, L([^;]+);", l):
            lambdas.add(n.replace("/", "."))
print("== 1d. the lambdas made there")
for m in methods("systemui.txt"):
    if m[0] in lambdas and m[1] in ("invoke", "get", "getAsInt", "run"):
        show(m, 40)

print("== 2. The editor: classes")
headers("systemui.txt", lambda c: editor(c) or c.endswith("NTCustomizeTileView"))
print("== 2b. NTCustomizeTileView in full; the editor's set-up methods")
for m in methods("systemui.txt"):
    if m[0].endswith("NTCustomizeTileView"):
        show(m, 80)
    elif editor(m[0]):
        if m[1] in ("<init>", "onFinishInflate", "show", "onConfigurationChanged",
                    "onCreateViewHolder", "onAttachedToWindow", "updateResources") or any(
                ("setClip" in l or "addItemDecoration" in l or "setEdgeEffect" in l
                 or "setOverScroll" in l) for l in m[3]):
            show(m, 90)
        else:
            print("   method", m[0] + "." + m[1] + ":" + m[2], len(m[3]), "lines")

print("== 3. QSTileViewImpl: fields, and how a state change sets the colours")
headers("systemui.txt", tile)
for m in methods("systemui.txt"):
    if tile(m[0]) and (m[1] in ("handleStateChanged", "setAllColors", "onStateChanged",
                               "getBackgroundColorForState", "updateResources", "init",
                               "<init>") or "olor" in m[1]):
        show(m, 120)
    elif tile(m[0]):
        print("   method", m[0] + "." + m[1] + ":" + m[2], len(m[3]), "lines")

print("== 4. The quick settings footer: classes")
headers("systemui.txt", lambda c: footer(c) and "$" not in c)
for m in methods("systemui.txt"):
    if footer(m[0]) and "$" not in m[0]:
        if any(k in m[1] for k in ("Visib", "visib", "Configuration", "Orientation", "update",
                                   "Expan", "onFinishInflate", "Edit", "edit")):
            show(m, 90)
        else:
            print("   method", m[0] + "." + m[1] + ":" + m[2], len(m[3]), "lines")

print("== 5. Resources: values")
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
want = re.compile(r"(ongoing_activity_chip|ongoing_call|status_bar_chip|chip_|qs_customize|"
                  r"customize|qs_footer|footer_action|qs_edit|split_notification_shade|"
                  r"status_bar_system_icons_height|status_bar_clock_size|status_bar_padding)")
for name, vals in entries.items():
    if want.search(name) and not name.startswith(("layout/", "drawable/", "string/", "id/")):
        print("   ", name, vals[:6])
print("== 6. Layouts")
def resolve(text):
    return re.sub(r"@(0x7f[0-9a-f]{6})", lambda m: "@" + res.get(m.group(1), m.group(1)), text)
lay = re.compile(r"layout/(.*chip.*|.*customize.*|qs_footer.*|footer_actions.*|.*qs_edit.*|"
                 r"status_bar|status_bar_contents.*|ongoing.*)$")
for name, vals in entries.items():
    if name.startswith("layout/") and lay.search(name):
        for cfg, val in vals:
            if "(file)" not in val:
                continue
            path = val.split("(file) ", 1)[1].split(" ")[0]
            print("=" * 20, name, "(" + (cfg or "default") + ")", path)
            out = subprocess.run([os.environ["AAPT2"], "dump", "xmltree", "--file", path, apk],
                                 capture_output=True, text=True).stdout
            for l in resolve(out).splitlines()[:220]:
                print("   ", l[:220])
PY
