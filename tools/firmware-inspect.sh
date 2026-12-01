#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (DebuG27, third round): Nothing's folder closes with one animation that also moves the
# launcher to Normal (Folder.animateClosed -> StateManager.createAnimationToNewWorkspace), and
# the rebind's startBinding closes floating views without animation while the launcher is not
# settled in Normal. This round prints the rest: whether the close helper also closes a folder
# that is already closing, what Folder.cancelAnimController does, when the instant close
# switches the state (isNeedSwitchLauncherState), how the animation's controller ends or
# cancels, the folder's close duration, and LauncherRootView.handleSystemWindowInsets.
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
APC = "com.android.launcher3.anim.AnimatorPlaybackController"
FAM = "com.android.launcher3.folder.NTFolderAnimationManager"

SECTIONS = {
    # 1. Closing floating views: the helper's loop and close(Z).
    "helper": lambda m, b: (m[0] == "com.android.launcher3.AbstractFloatingViewHelper")
        or (m[0] == FLOAT and m[1] in ("close", "isOpen", "getOpenView", "getAnyView")),
    # 2. The folder's own steps around a close.
    "folder": lambda m, b: (m[0] == FOLDER and m[1] in ("cancelAnimController", "isNeedSwitchLauncherState",
        "isAnimControllerRunning", "reverseToClose", "addAnimationStartListeners", "closeComplete"))
        or m[0] in ("com.android.launcher3.folder.t", "com.android.launcher3.folder.w")
        or (m[0].startswith(FOLDER + "$") and m[1] in ("onAnimationEnd", "onAnimationCancel", "onAnimationStart", "run")),
    # 3. The animation's controller: how it starts, ends and cancels.
    "controller": lambda m, b: (m[0] == APC and m[1] in ("start", "dispatchOnStart", "dispatchOnEnd",
        "dispatchOnCancel", "setEndAction", "getAnimationPlayer", "<init>", "pause", "onAnimationUpdate"))
        or (m[0].startswith(APC + "$") and m[1].startswith("onAnimation"))
        or (m[0] == "com.android.launcher3.anim.AnimationSuccessListener"),
    # 4. Insets: why Nothing did not reapply the state at 17.471.
    "insets": lambda m, b: m[0] == "com.android.launcher3.LauncherRootView" and m[1] == "handleSystemWindowInsets",
    # 5. The test the rebind uses.
    "stable": lambda m, b: m[0] == STATES and m[1] in ("isInStableState", "isInTransition"),
    # 6. The folder's close animation: its durations only.
    "duration": lambda m, b: m[0] == FAM,
}
GOT = {k: [] for k in SECTIONS}
for m in methods("launcher.txt"):
    b = body(m)
    for k, want in SECTIONS.items():
        if want(m, b):
            GOT[k].append(m)

print("== 1. Closing floating views")
for m in GOT["helper"]:
    show(m, 70)
print("== 2. The folder's steps around a close")
for m in GOT["folder"][:40]:
    show(m, 90)
print("== 3. The animation's controller")
for m in GOT["controller"][:30]:
    show(m, 70)
print("== 4. LauncherRootView.handleSystemWindowInsets")
for m in GOT["insets"]:
    show(m, 90)
print("== 5. StateManager's stable-state test")
for m in GOT["stable"]:
    show(m, 40)
print("== 6. NTFolderAnimationManager: durations")
for m in GOT["duration"]:
    keep = [l for l in m[3] if re.search(r"uration|getInteger|setStartDelay", l)]
    if keep:
        print("=" * 20, m[0] + "." + m[1] + ":" + m[2], f"({len(keep)} of {len(m[3])} lines)")
        for l in keep[:30]:
            print("   ", l[:220])
PY
