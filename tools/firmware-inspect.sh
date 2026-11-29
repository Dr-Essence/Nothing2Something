#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (0.70.64): the order the launcher binds its pages in after a turn, for the module's
# rotation hold (LandscapeGrid.hookRebindHold), which waits for finishBindingItems while it
# stops the launcher from drawing: Launcher.onInitialBindComplete, the class that runs the
# pending binds once the workspace has drawn (Launcher3's ViewOnDrawExecutor), and every
# method that queues or calls finishBindingItems.
set -e
T=$1
bash tools/firmware-collect.sh "$T" fw
DEX=$(ls "$ANDROID_HOME"/build-tools/*/dexdump | sort -V | tail -1)
mkdir -p dex
for apk in $(find fw -path '*com.nothing.launcher*' -name '*.apk'); do
  unzip -oq "$apk" 'classes*.dex' -d dex
done
for f in dex/classes*.dex; do "$DEX" -d "$f"; done > launcher.txt
python3 - <<'PY'
import re
text = open("launcher.txt", errors="replace").read()
# Each method's disassembly starts with a line "|[offset] class.method:(signature)".
head = re.compile(r"^\s*[0-9a-f]+:\s+\|\[[0-9a-f]+\] (\S+)\.([^.:]+):(\S+)\s*$")
methods, current = [], None
for line in text.split("\n"):
    m = head.match(line)
    if m:
        current = [m.group(1), m.group(2), m.group(3), []]
        methods.append(current)
    elif current is not None and "|" in line:
        current[3].append(line.split("|", 1)[1])
    elif current is not None and line.strip() == "":
        current = None

def show(m, limit=160):
    print("=" * 20, m[0] + "." + m[1] + ":" + m[2])
    for l in m[3][:limit]:
        print("   ", l[:200])
    if len(m[3]) > limit:
        print("    ...", len(m[3]) - limit, "more lines")

print("== methods:", len(methods))
print("== Launcher.onInitialBindComplete")
for m in methods:
    if m[1] == "onInitialBindComplete":
        show(m)
print("== the pending-bind executor (a class with onDraw and onLoadAnimationCompleted)")
classes = {}
for m in methods:
    classes.setdefault(m[0], set()).add(m[1])
for cls, names in sorted(classes.items()):
    if "onDraw" in names and ("onLoadAnimationCompleted" in names or "ViewOnDrawExecutor" in cls):
        for m in methods:
            if m[0] == cls:
                show(m, 60)
print("== every method that names finishBindingItems")
for m in methods:
    if m[1] != "finishBindingItems" and any("finishBindingItems" in l for l in m[3]):
        show(m, 220)
print("== Launcher.rebindCallbacks and the model's rebind")
for m in methods:
    if m[1] in ("rebindCallbacks", "rebindModel") and "launcher3" in m[0]:
        show(m, 60)
PY
