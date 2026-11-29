#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (after 0.70.67): why Android's window manager refused the window setting 0.70.67 used to
# keep full-screen apps below the camera, and how an app's window insets are made:
#  1. services.jar: DisplayPolicy.adjustWindowParamsLw, which threw "Main window ... that isn't
#     translucent trying to fit insets" (Dr.Essence's log of 14:52, Helium and IronFox).
#  2. framework.jar: ViewRootImpl.getWindowInsets and dispatchApplyInsets,
#     InsetsController.calculateInsets and InsetsState.calculateInsets, the path that gives an
#     app the insets it lays itself out with.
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
dump fw/"$T"/system/framework.jar > framework.txt
dump fw/"$T"/system/services.jar > services.txt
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

print("== 1. services.jar: DisplayPolicy.adjustWindowParamsLw")
for m in methods("services.txt"):
    if m[0] == "com.android.server.wm.DisplayPolicy" and m[1] == "adjustWindowParamsLw":
        show(m, 700)
print("== 2. framework.jar: how an app's insets are made")
wanted = {("android.view.ViewRootImpl", "getWindowInsets"),
          ("android.view.ViewRootImpl", "dispatchApplyInsets"),
          ("android.view.InsetsController", "calculateInsets"),
          ("android.view.InsetsState", "calculateInsets")}
for m in methods("framework.txt"):
    if (m[0], m[1]) in wanted:
        show(m, 260)
PY
