#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (0.70.66, second part): what calls LauncherModel.refreshAndBindWidgetsAndShortcuts.
# DebuG26 (29 November): it ran every 5 s on the launcher's model thread (each time loading
# every app's widgets), which kept that thread from filling the pages out of view; DebuG23
# (8 November) has it twice in 26 minutes. Prints every caller, their callers, and the task
# classes in its stack (d3, p2, x7.v).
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
def callers(target):
    return [m for m in methods if any(target in l for l in m[3])]
level1 = callers("LauncherModel;.refreshAndBindWidgetsAndShortcuts")
print("== callers of refreshAndBindWidgetsAndShortcuts")
for m in level1:
    show(m, 80)
print("== their callers")
for m in level1:
    sig = "L" + m[0].replace(".", "/") + ";." + m[1] + ":"
    for c in callers(sig):
        show(c, 60)
print("== the task classes in its stack")
for m in methods:
    if m[0] in ("com.android.launcher3.d3", "com.android.launcher3.p2", "x7.v") and m[1] in (
            "run", "execute", "update", "<init>"):
        show(m, 60)
print("== NTLauncher.rebindCallbacks and Launcher.onHandleConfigurationChanged")
for m in methods:
    if (m[0], m[1]) in (("com.nothing.launcher.NTLauncher", "rebindCallbacks"),
                        ("com.android.launcher3.Launcher", "onHandleConfigurationChanged")):
        show(m, 80)

PY
