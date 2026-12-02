#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (frosted drawer black, round 25): Dr.Essence's LSPosed log of 1 December 23:28:55 has
# "drawer frosted glass: scrim opaque but the drawer state is not ALL_APPS", while the live
# blur's check, which reads the same state through the depth controller's mLauncher, works.
# The frosted check reads the state through the ScrimView's own context. This round prints how
# the launcher inflates its root view (StatefulActivity.inflateRootView, and any themed
# inflater), how Nothing's own code finds the activity from a view's context
# (ActivityContext.lookupContext), the launcher's states (LauncherState.<clinit>), every class
# built on AllAppsState, and every place that makes a ScrimView in code.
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

SCRIM = "com.android.launcher3.views.ScrimView"
STATES = "com.android.launcher3.LauncherState"
ALLAPPS = "com.android.launcher3.uioverrides.states.AllAppsState"

SECTIONS = {
    # 1. How the root view (and with it the ScrimView) is inflated, and with which context.
    "inflate": lambda m, b: m[1] == "inflateRootView" or (m[0] == "com.android.launcher3.views.ActivityContext"
        and m[1] == "lookupContext"),
    # 2. The launcher's states, and who builds an AllAppsState.
    "states": lambda m, b: (m[0] == STATES and m[1] == "<clinit>") or ("AllAppsState;.<init>" in b),
    # 3. Every place that makes a ScrimView in code (its context).
    "scrims": lambda m, b: "new-instance" in b and "Lcom/android/launcher3/views/ScrimView;" in b
        and "ScrimView;.<init>" in b,
}
GOT = {k: [] for k in SECTIONS}
for m in methods("launcher.txt"):
    b = body(m)
    for k, want in SECTIONS.items():
        if want(m, b):
            GOT[k].append(m)

print("== 1. inflateRootView and ActivityContext.lookupContext")
for m in GOT["inflate"]:
    show(m, 80)
print("== 2. LauncherState.<clinit> and who builds an AllAppsState")
for m in GOT["states"]:
    show(m, 160)
print("== 2b. Classes built on AllAppsState or LauncherState")
cur = None
with open("launcher.txt", errors="replace") as f:
    for line in f:
        d = re.match(r"\s*Class descriptor\s*:\s*'L([^;]+);'", line)
        if d:
            cur = d.group(1).replace("/", ".")
            continue
        sup = re.match(r"\s*Superclass\s*:\s*'L([^;]+);'", line)
        if sup and cur:
            s_ = sup.group(1).replace("/", ".")
            if s_ in (ALLAPPS, STATES):
                print("   ", cur, "extends", s_)
            cur = None
print("== 3. Where a ScrimView is made in code")
for m in GOT["scrims"]:
    keep = [l for l in m[3] if "ScrimView" in l or "Context" in l]
    print("=" * 20, m[0] + "." + m[1] + ":" + m[2])
    for l in keep[:12]:
        print("   ", l[:200])
PY
