#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (after 0.70.68): before telling a full-screen app built for Android 15+ that the camera's
# strip is still taken (Camera area left off), how Android makes and hands out an app's window
# insets, so nothing else the app is told changes (the keyboard's room above all):
#  - WindowInsets.Builder(WindowInsets) and build(): whether they keep the legacy "system window"
#    types (InsetsState.calculateInsets sets systemBars | displayCutout, and the keyboard with
#    adjustResize);
#  - the WindowInsets copy constructor and getSystemWindowInsets;
#  - View/ViewGroup.dispatchApplyWindowInsets and DecorView.onApplyWindowInsets, the path the
#    insets take from the window to the app's views;
#  - the hidden-API flags of WindowInsets' fields (whether an app process may read them).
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

wanted = {("android.view.WindowInsets$Builder", "<init>"),
          ("android.view.WindowInsets$Builder", "build"),
          ("android.view.WindowInsets", "<init>"),
          ("android.view.WindowInsets", "getSystemWindowInsets"),
          ("android.view.View", "dispatchApplyWindowInsets"),
          ("android.view.ViewGroup", "dispatchApplyWindowInsets"),
          ("com.android.internal.policy.DecorView", "onApplyWindowInsets")}
print("== 1. framework.jar: how an app's insets are made and handed out")
for m in methods("framework.txt"):
    if (m[0], m[1]) in wanted:
        # Only the copy constructors of WindowInsets and its Builder, not every constructor.
        if m[1] == "<init>" and "Landroid/view/WindowInsets;)V" not in m[2]:
            continue
        show(m, 160)
print("== 2. the class blocks of WindowInsets and its Builder (fields, access, hidden-API flags)")
with open("framework.txt", errors="replace") as f:
    printing = False
    count = 0
    for line in f:
        if "Class descriptor" in line:
            printing = ("'Landroid/view/WindowInsets;'" in line or
                        "'Landroid/view/WindowInsets$Builder;'" in line)
            count = 0
        if printing and count < 140 and ("Class descriptor" in line or "name" in line or
                                         "type" in line or "access" in line or
                                         "hiddenapi" in line.lower() or "fields" in line.lower()):
            print("   ", line.rstrip()[:160])
            count += 1
        if printing and "Direct methods" in line:
            printing = False
PY
