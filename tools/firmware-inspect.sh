#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (for 0.70.72: Dr.Essence chose Option 1 for the status bar pill and asked for quick
# settings editing in landscape), third round:
#  1. The pill: the Clock's own methods (does it measure itself), the chip code that touches
#     sizes or margins, SecondaryOngoingActivityChip, and who finds the chip views.
#  2. Editing in landscape: the footer's edit button (its click, every place its visibility is
#     set), QSPanelController.showEdit, Nothing's editor controller (NTQSCustomizerController,
#     with its configuration listener) and the bottom sheet's controller, in full.
#  3. Every method in the quick settings code and System UI's Launcher3 copy that reads the
#     screen's orientation, and the quick settings resources made for landscape.
#  4. The footer's layout, with the edit button.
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
def body(m):
    return " ".join(m[3])

# One pass over the whole dump (it is too big to hold in memory): each method goes to the
# sections that want it.
SIZE_KEYS = ("LayoutParams", "setPadding", "Margin", "setTranslation", "setScale", "requestLayout",
             "setMinimumHeight", "setMaxHeightFetcher", "getHeight", "setLeft", "offsetLeftAndRight")
QS = ("com.nothing.systemui.qs.", "com.android.systemui.qs.", "com.android.launcher3.")
SECTIONS = {
    "clock": lambda m, b: m[0] == "com.android.systemui.statusbar.policy.Clock",
    "chipsize": lambda m, b: (".statusbar.chips.ui.view." in m[0] or ".statusbar.chips.ui.binder." in m[0])
        and ("SecondaryOngoingActivityChip" in m[0] or any(k in b for k in SIZE_KEYS)),
    "chipids": lambda m, b: "ongoing_activity_chip_primary" in b or "ongoing_activity_chip_secondary" in b,
    "footer": lambda m, b: m[0].startswith("com.android.systemui.qs.QSFooterViewController")
        and not m[0].endswith("_Factory"),
    "footervis": lambda m, b: "QSFooter;.setVisibility" in b or "QSFooterViewController;.setVisibility" in b,
    "panel": lambda m, b: m[0] in ("com.android.systemui.qs.QSPanelController",
        "com.android.systemui.qs.QSPanelControllerBase")
        and ("Edit" in m[1] or "ustomiz" in m[1] or "onConfigurationChanged" in m[1]),
    "ntcustomizer": lambda m, b: m[0].startswith("com.nothing.systemui.qs.customize.NTQSCustomizerController")
        and not m[0].endswith("_Factory") and not m[1].startswith("access$"),
    "sheetctl": lambda m, b: m[0].startswith("com.nothing.systemui.qs.customize.QSTilesBottomSheetController")
        and not m[0].endswith("_Factory") and not m[1].startswith("access$"),
    "showers": lambda m, b: "NTQSCustomizerController;.show:()V" in b,
    "qsimpl": lambda m, b: (m[0].endswith(".QSImpl") or m[0].endswith(".QSImplEx"))
        and ("ustomiz" in m[1] or "onConfigurationChanged" in m[1]),
    "orient": lambda m, b: m[0].startswith(QS)
        and "Landroid/content/res/Configuration;.orientation:I" in b,
    "island": lambda m, b: (m[0].startswith("com.nothing.systemui.qs.") or "launcher3.dragndrop" in m[0]
        or m[0].startswith("com.android.launcher3.Workspace"))
        and ("isLandscape" in b or "isLandscape" in m[1]),
}
GOT = {k: [] for k in SECTIONS}
for m in methods("systemui.txt"):
    b = body(m)
    for k, want in SECTIONS.items():
        if want(m, b):
            GOT[k].append(m)

print("== 1. The pill")
print("-- the Clock's declared methods")
for m in GOT["clock"]:
    print("   method", m[1] + ":" + m[2], len(m[3]), "lines")
    if m[1] in ("onMeasure", "onLayout"):
        show(m, 80)
print("-- chip view and binder code that touches sizes, margins or layout params")
for m in GOT["chipsize"]:
    show(m, 120)
print("-- code that finds the chip views by id")
for m in GOT["chipids"]:
    show(m, 160)

print("== 2. Editing in landscape")
print("-- the footer controller, in full")
for m in GOT["footer"]:
    show(m, 90)
print("-- who sets the footer's visibility")
for m in GOT["footervis"]:
    show(m, 60)
print("-- QSPanelController: showEdit and customizing")
for m in GOT["panel"]:
    show(m, 90)
print("-- Nothing's editor controller and its inner classes, in full")
for m in GOT["ntcustomizer"]:
    show(m, 120)
print("-- the bottom sheet's controller, in full")
for m in GOT["sheetctl"]:
    show(m, 120)
print("-- who shows the editor")
for m in GOT["showers"]:
    show(m, 80)
print("-- QSImpl and QSImplEx: customizing")
for m in GOT["qsimpl"]:
    show(m, 90)

print("== 3. Orientation checks in the quick settings code and System UI's Launcher3 copy")
for m in GOT["orient"]:
    print("   method", m[0] + "." + m[1] + ":" + m[2], len(m[3]), "lines")
for m in GOT["orient"]:
    if m[0].startswith("com.nothing.systemui.qs.customize.") \
            or m[0].startswith("com.nothing.systemui.qs.QSTilesBottomSheet") \
            or "Edit" in m[1] or "ustomiz" in m[1] or "Drag" in m[0]:
        show(m, 70)
print("-- isLandscape in the editor and the drag code")
for m in GOT["island"]:
    print("   method", m[0] + "." + m[1] + ":" + m[2], len(m[3]), "lines")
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
print("-- resources with a landscape value, in quick settings and the editor")
want = re.compile(r"(qs_|tiles|customiz|bottom_sheet|footer|edit|nt_qs)")
for name, vals in entries.items():
    if want.search(name) and any("land" in cfg for cfg, _ in vals):
        print("   ", name, [(cfg or "default", v[:60]) for cfg, v in vals])
def resolve(text):
    return re.sub(r"@(0x7f[0-9a-f]{6})", lambda m: "@" + res.get(m.group(1), m.group(1)), text)

print("== 4. The footer's layout (the edit button)")
for name, vals in entries.items():
    if name in ("layout/qs_footer_impl", "layout/nt_qs_footer_impl", "layout/qs_panel",
                "layout/qs_customize_panel_content", "layout/qs_customize_panel"):
        for cfg, val in vals:
            if "(file)" not in val:
                continue
            path = val.split("(file) ", 1)[1].split(" ")[0]
            print("=" * 20, name, "(" + (cfg or "default") + ")", path)
            out = subprocess.run([os.environ["AAPT2"], "dump", "xmltree", "--file", path, apk],
                                 capture_output=True, text=True).stdout
            for l in resolve(out).splitlines()[:160]:
                print("   ", l[:220])
PY
