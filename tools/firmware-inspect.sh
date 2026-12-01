#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (DebuG27, 1 December): a turn of the home screen while a folder was open left the home
# screen invisible until the next state change. Nothing's launcher logged "onSaveInstanceState:
# force change Folder to NORMAL state" and started its state transition to Normal, which never
# ended. This round prints the code that logs that line, Nothing's Folder state, and how the
# launcher applies a state after a turn (StateManager, Launcher's configuration and device
# profile changes), in the CMF Phone 1's launcher.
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
APK=$(find fw -path '*com.nothing.launcher*' -name '*.apk' | head -1)
echo "Launcher: $APK"
dump $(find fw -path '*com.nothing.launcher*' -name '*.apk') > launcher.txt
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

STATES = "com.android.launcher3.statemanager.StateManager"
LAUNCHER = "com.android.launcher3.Launcher"

# One pass over the whole dump (it is too big to hold in memory): each method goes to the
# sections that want it.
SECTIONS = {
    # 1. The code that logs the forced change, in full.
    "force": lambda m, b: "force change" in b or "Folder to NORMAL" in b,
    # 2. Nothing's Folder state: any LauncherState subclass named for folders, every method.
    "folderstate": lambda m, b: re.search(r"states?\.[A-Za-z]*Folder[A-Za-z]*State|FolderState", m[0]) is not None,
    # 3. How a state is applied and a transition ends.
    "manager": lambda m, b: m[0] == STATES and re.search(r"^(reapplyState|cancelAnimation|goToState|onStateTransitionEnd|onStateTransitionStart|createAnimationToNewWorkspace|setRestState|moveToRestState)$", m[1]) is not None,
    # 4. The launcher's configuration and device profile changes, and its save.
    "launcher": lambda m, b: m[0] in (LAUNCHER, "com.android.launcher3.uioverrides.QuickstepLauncher")
        and re.search(r"^(onSaveInstanceState|onConfigurationChanged|reapplyUi|onDeviceProfileChanged|onIdpChanged|onDeviceProfileInitiated|onHandleConfigurationChanged|onInitialBindComplete|finishBindingItems|startBinding)$", m[1]) is not None,
    # 5. Where Folder becomes a launcher state (its static field and who reads it).
    "folderfield": lambda m, b: m[0] == "com.android.launcher3.LauncherState" and m[1] == "<clinit>",
}
GOT = {k: [] for k in SECTIONS}
for m in methods("launcher.txt"):
    b = body(m)
    for k, want in SECTIONS.items():
        if want(m, b):
            GOT[k].append(m)

print("== 1. The forced change to Normal")
for m in GOT["force"]:
    show(m, 160)
print("== 2. Nothing's Folder state")
for m in GOT["folderstate"][:30]:
    show(m, 60)
print("== 3. StateManager: applying a state, ending a transition")
for m in GOT["manager"]:
    show(m, 140)
print("== 4. Launcher: save, configuration and device profile changes, binding")
for m in GOT["launcher"]:
    show(m, 160)
print("== 5. LauncherState's states")
for m in GOT["folderfield"]:
    show(m, 120)
PY
