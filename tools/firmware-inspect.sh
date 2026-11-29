#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (for 0.70.70):
#  1. Nothing's System UI: which callbacks name the app that controls the status bar
#     (onSystemBarAttributesChanged, CommandQueue), and the status bar state repository the
#     OLED saver already hooks, so the saver can keep the bar faded while a full-screen app
#     left out of Camera area is open (Full screen: Always).
#  2. services.jar: how the window manager starts its rotation sensor and keeps or clears the
#     last rotation it proposed (WindowOrientationListener.enable, OrientationSensorJudge,
#     DisplayRotation.updateOrientationListenerLw and needSensorRunning), for the unlock
#     rotation bug (Dr.Essence's log of 17:12: the screen took a reading minutes old when
#     auto-rotate was switched on for 0.1 s).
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
dump fw/"$T"/system/services.jar > services.txt
dump $(find fw -path '*com.android.systemui*' -name '*.apk') > systemui.txt
python3 - <<'PY'
import re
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
        print("   ", l[:200])
    if len(m[3]) > limit:
        print("    ...", len(m[3]) - limit, "more lines")

print("== 1. System UI")
repo_methods, attrs = [], []
for m in methods("systemui.txt"):
    if m[1] == "onSystemBarAttributesChanged":
        attrs.append(m)
    if m[0].startswith("com.android.systemui.statusbar.data.repository.StatusBarModePerDisplayRepositoryImpl"):
        repo_methods.append(m[0] + "." + m[1] + ":" + m[2])
print("== 1a. every onSystemBarAttributesChanged (signature, then the first lines)")
for m in attrs:
    show(m, 40)
print("== 1b. StatusBarModePerDisplayRepositoryImpl and its inner classes: method list")
for n in repo_methods:
    print("   ", n)

print("== 2. services.jar: the rotation sensor")
wanted = {("com.android.server.wm.WindowOrientationListener", "enable"),
          ("com.android.server.wm.WindowOrientationListener", "getProposedRotation"),
          ("com.android.server.wm.WindowOrientationListener$OrientationSensorJudge", None),
          ("com.android.server.wm.DisplayRotation", "updateOrientationListenerLw"),
          ("com.android.server.wm.DisplayRotation", "needSensorRunning")}
for m in methods("services.txt"):
    if (m[0], m[1]) in wanted or (m[0], None) in wanted:
        show(m, 150)
PY
