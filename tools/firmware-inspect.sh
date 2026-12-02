#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (frosted drawer black, Dr.Essence and a Phone (2) tester): with the Nothing OS 5 frosted
# look the module makes the drawer's scrim colour fully opaque, with the live blur it does not.
# Nothing's ScrimView tells listeners when it turns fully opaque (isFullyOpaque,
# mOpaquenessListeners, firmware run 20). This round prints who listens and what they do: every
# method that adds or removes such a listener or asks isFullyOpaque, the Runnables they pass,
# every method that makes a surface opaque (Transaction.setOpaque), and the depth controllers.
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
BDC = "com.android.quickstep.util.BaseDepthController"
DC = "com.android.launcher3.statehandlers.DepthController"

SECTIONS = {
    # 1. Who listens to the scrim's opaqueness, and who asks whether it is fully opaque.
    "users": lambda m, b: m[0] != SCRIM and ("ScrimView;.addOpaquenessListener" in b
        or "ScrimView;.removeOpaquenessListener" in b or "ScrimView;.isFullyOpaque" in b),
    # 2. Who makes a surface opaque or not.
    "opaque": lambda m, b: "SurfaceControl$Transaction;.setOpaque:" in b,
    # 3. The depth controllers, whole (their lambdas too, by name).
    "depth": lambda m, b: m[0] in (BDC, DC) or m[0].startswith(DC + "$") or m[0].startswith(BDC + "$"),
}
GOT = {k: [] for k in SECTIONS}
ALL = {}
for m in methods("launcher.txt"):
    b = body(m)
    ALL.setdefault(m[0], []).append(m)
    for k, want in SECTIONS.items():
        if want(m, b):
            GOT[k].append(m)

print("== 1. Who listens to the scrim's opaqueness, or asks isFullyOpaque")
types = set()
for m in GOT["users"]:
    show(m, 160)
    for l in m[3]:
        for t in re.findall(r"(?:new-instance|iget-object|sget-object)[^,]*,[^L]*L([\w/$]+);", l):
            types.add(t.replace("/", "."))
        for t in re.findall(r":L([\w/$]+);\s*//\s*field", l):
            types.add(t.replace("/", "."))
print("== 1b. run() of the types those methods make or read (the listeners)")
for t in sorted(types):
    for m in ALL.get(t, []):
        if m[1] == "run" or (m[1] == "<init>" and len(ALL.get(t, [])) < 6):
            show(m, 60)
print("== 2. Who calls Transaction.setOpaque")
for m in GOT["opaque"]:
    show(m, 200)
print("== 3. The depth controllers")
for m in GOT["depth"][:80]:
    show(m, 120)
PY
