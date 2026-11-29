#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (for 0.70.72: quick settings editing in landscape), fourth round: how much room
# Nothing's editor sheet gets. QSTilesBottomSheetController.adjustBottomSheetHeight gives it the
# drag layer's height below the quick settings footer, less two sizes read here
# (nt_qs_panel_qs_to_edit_translation_*), plus the sheet's bottom inset. Also: the sheet's own
# methods (QSTilesBottomSheet: its inset, measure and show), what moves the quick settings
# panel when editing starts (notifyQSScrollerTranslation and who answers it), and which
# layout holds System UI's Launcher3 drag layer.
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
SECTIONS = {
    "sheet": lambda m, b: m[0] == "com.nothing.systemui.qs.QSTilesBottomSheet"
        and not m[1].startswith("access$"),
    "translation": lambda m, b: "notifyQSScrollerTranslation" in m[1]
        or "QSScrollerTranslation" in b or "nt_qs_panel_qs_to_edit_translation" in b,
    "draglayer": lambda m, b: "launcher3/dragndrop/DragLayer;" in b
        and (m[0].startswith("com.android.systemui.qs.") or m[0].startswith("com.nothing.systemui.qs."))
        and ("findViewById" in b or "inflate" in b or "getDragLayer" in b),
}
GOT = {k: [] for k in SECTIONS}
for m in methods("systemui.txt"):
    b = body(m)
    for k, want in SECTIONS.items():
        if want(m, b):
            GOT[k].append(m)

print("== 1. The editor sheet's own methods (QSTilesBottomSheet)")
for m in GOT["sheet"]:
    show(m, 90)
print("== 2. What moves the quick settings panel when editing starts")
for m in GOT["translation"]:
    show(m, 90)
print("== 3. Quick settings code that reaches the Launcher3 drag layer")
for m in GOT["draglayer"][:25]:
    show(m, 50)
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
print("== 4. The editor's sizes")
for name, vals in entries.items():
    if re.search(r"(nt_qs_panel_qs_to_edit|qs_edit_mode|nt_qs_edit|bottom_sheet|qs_tiles_sheet"
                 r"|nt_qs_tile_sheet|customize_tile|qs_customize)", name):
        print("   ", name, [(cfg or "default", v[:60]) for cfg, v in vals])
def resolve(text):
    return re.sub(r"@(0x7f[0-9a-f]{6})", lambda m: "@" + res.get(m.group(1), m.group(1)), text)
print("== 5. Layouts that hold the Launcher3 drag layer or the editor sheet")
for name, vals in entries.items():
    if not name.startswith("layout/"):
        continue
    for cfg, val in vals:
        if "(file)" not in val:
            continue
        path = val.split("(file) ", 1)[1].split(" ")[0]
        out = subprocess.run([os.environ["AAPT2"], "dump", "xmltree", "--file", path, apk],
                             capture_output=True, text=True).stdout
        if "launcher3.dragndrop.DragLayer" in out or "QSTilesBottomSheet" in out:
            print("=" * 20, name, "(" + (cfg or "default") + ")", path)
            for l in resolve(out).splitlines()[:140]:
                print("   ", l[:220])
PY
