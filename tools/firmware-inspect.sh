#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (0.70.66): how the launcher fills the pages out of view after a bind, and what throws
# that work away. DebuG26: after every turn only the page in view was filled; the log shows
# "LauncherBinder: Starting async inflation", "ViewOnDrawExecutor: Cancelling tasks" and "Too
# many consecutive reloads, skipping obsolete view inflation", and pages 2 and 3 got their
# widgets only minutes later. Prints every method that logs or calls those, the binder's
# workspace methods, ModelCallbacks' bind methods and the small runnables they hand around.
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

shown = set()
def show(m, limit=200):
    key = (m[0], m[1], m[2])
    if key in shown:
        return
    shown.add(key)
    print("=" * 20, m[0] + "." + m[1] + ":" + m[2])
    for l in m[3][:limit]:
        print("   ", l[:190])
    if len(m[3]) > limit:
        print("    ...", len(m[3]) - limit, "more lines")

def names(m, *words):
    return any(any(w in l for w in words) for l in m[3])

print("== methods:", len(methods))
print("== methods logging the inflation, the reload skip or the cancel")
for m in methods:
    if names(m, '"Starting async inflation"', '"Starting sync inflation"',
             'Too many consecutive reloads', '"Cancelling tasks"', '"Calling onCompleteSignal"'):
        show(m, 260)
print("== the binder (BaseLauncherBinder and its inner classes)")
for m in methods:
    if "model.BaseLauncherBinder" in m[0]:
        show(m, 160)
print("== ModelCallbacks: binding, pending binds, finishing")
for m in methods:
    if m[0] == "com.android.launcher3.ModelCallbacks" and m[1] in (
            "startBinding", "clearPendingBinds", "finishBindingItems", "bindInflatedItems",
            "onInitialBindComplete", "bindItems", "bindScreens", "getPagesToBindSynchronously"):
        show(m, 120)
print("== the runnables onInitialBindComplete hands around (r3, s3, t3) and NTLauncher's e0")
for m in methods:
    if m[0] in ("com.android.launcher3.r3", "com.android.launcher3.s3", "com.android.launcher3.t3",
                "com.nothing.launcher.e0"):
        show(m, 40)
print("== LauncherModel: startLoader, addCallbacksAndLoad, rebindCallbacks, forceReload")
for m in methods:
    if m[0] == "com.android.launcher3.LauncherModel" and m[1] in (
            "startLoader", "addCallbacksAndLoad", "rebindCallbacks", "forceReload",
            "stopLoader"):
        show(m, 140)
print("== who calls rebindCallbacks or forceReload in the launcher")
for m in methods:
    if names(m, "LauncherModel;.rebindCallbacks", "Launcher;.rebindCallbacks",
             "LauncherModel;.forceReload"):
        print("call:", m[0] + "." + m[1])
PY
