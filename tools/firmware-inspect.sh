#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (DebuG27, 1 December, second round): after a turn with a folder open, Nothing's launcher
# started its state transition to Normal (the folder closing, from onSaveInstanceState) and
# never ended it; the folder itself left the drag layer 213 ms later. This round prints Nothing's
# Folder state (pa.b), the code that enters and leaves it, how the folder's close drives the
# state, what the rebind's startBinding closes, and who cancels a state animation.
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
FOLDER = "com.android.launcher3.folder.Folder"
FLOAT = "com.android.launcher3.AbstractFloatingView"

# One pass over the whole dump (it is too big to hold in memory): each method goes to the
# sections that want it.
SECTIONS = {
    # 1. Nothing's Folder states (FOLDER_STATE is pa.b, FOLDER_SPRING_LOADED is pa.a), every method.
    "folderstate": lambda m, b: m[0] in ("pa.b", "pa.a"),
    # 2. Every method that reads FOLDER_STATE: where the launcher enters and leaves it.
    "folderusers": lambda m, b: "LauncherState;.FOLDER_STATE:" in b and m[0] != "com.android.launcher3.LauncherState",
    # 3. The folder's close: Folder's close steps, and any folder method that changes the state.
    "folderclose": lambda m, b: (m[0] == FOLDER and re.search(r"^(close|handleClose|animateClosed|closeComplete|onDetachedFromWindow|startAnimation)$", m[1]) is not None)
        or (m[0].startswith(FOLDER) and ("StateManager;.goToState" in b or "createAnimationToNewWorkspace" in b or "closeComplete" in b)),
    # 4. The rebind's first and last steps (what startBinding closes and resets).
    "binding": lambda m, b: m[0] in ("com.android.launcher3.ModelCallbacks", "com.nothing.launcher.NTLauncher")
        and m[1] in ("startBinding", "finishBindingItems", "onInitialBindComplete"),
    # 5. Closing floating views (the folder is one), and the drag layer's log of a removed one.
    "floating": lambda m, b: (m[0] == FLOAT and m[1] in ("closeOpenViews", "closeAllOpenViewsExcept", "closeAllOpenViews", "closeOpenContainer"))
        or "FloatingView isAdd" in b,
    # 6. A state animation's start and end, and who cancels it.
    "animated": lambda m, b: m[0].startswith("com.android.launcher3.statemanager.")
        and (m[1] in ("goToStateAnimated", "createAnimationToNewWorkspaceInternal", "createStateAnimationListener", "reset")
             or "StateManager;.onStateTransitionStart" in b or "StateManager;.onStateTransitionEnd" in b),
}
# Callers only (class and method names), for the calls that can end or cut a state animation.
CALLS = {
    "StateManager.cancelAnimation": "StateManager;.cancelAnimation:",
    "StateManager.reapplyState(Z)": "StateManager;.reapplyState:(Z)",
    "StateManager$AnimationState.reset": "StateManager$AnimationState;.reset:",
    "Folder.close / closeComplete": "folder/Folder;.close",
    "LauncherState.FLAG_HIDE_WORKSPACE": "LauncherState;.FLAG_HIDE_WORKSPACE:",
}
GOT = {k: [] for k in SECTIONS}
CALLERS = {k: [] for k in CALLS}
for m in methods("launcher.txt"):
    b = body(m)
    for k, want in SECTIONS.items():
        if want(m, b):
            GOT[k].append(m)
    for k, needle in CALLS.items():
        if needle in b:
            CALLERS[k].append(m[0] + "." + m[1] + ":" + m[2])

# The floating view types are constants (static final ints): read them from the class header,
# where dexdump writes each static field's name and then its value.
print("== 0. AbstractFloatingView's types")
cls = name = None
with open("launcher.txt", errors="replace") as f:
    for line in f:
        c = re.search(r"Class descriptor\s*:\s*'L([^;]+);'", line)
        if c:
            cls, name = c.group(1).replace("/", "."), None
            continue
        if cls != FLOAT:
            continue
        n = re.search(r"^\s*name\s*:\s*'([^']+)'", line)
        if n:
            name = n.group(1)
            continue
        v = re.search(r"^\s*value\s*:\s*(.+)$", line)
        if v and name:
            print("   ", name, "=", v.group(1)[:80])
            name = None

print("== 1. Nothing's Folder states (pa.b, pa.a)")
for m in GOT["folderstate"]:
    show(m, 60)
print("== 2. Who reads FOLDER_STATE")
for m in GOT["folderusers"][:40]:
    show(m, 110)
print("== 3. The folder's close")
for m in GOT["folderclose"][:30]:
    show(m, 130)
print("== 4. The rebind's start and end")
for m in GOT["binding"]:
    show(m, 140)
print("== 5. Closing floating views")
for m in GOT["floating"]:
    show(m, 90)
print("== 6. A state animation: start, end, reset")
for m in GOT["animated"][:20]:
    show(m, 90)
print("== 7. Callers")
for k, names in CALLERS.items():
    print("--", k, f"({len(names)})")
    for n in names[:60]:
        print("   ", n[:200])
PY
