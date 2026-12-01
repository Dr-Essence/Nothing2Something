#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (the glass drawer, a Phone (2) tester's recording of 1 December): with Glass drawer look
# "Nothing OS 5 frosted" the drawer showed black around its cards. In the module's code that
# black can only be Nothing's opaque scrim colour (set for the frosted look) drawn without the
# glass, when the scrim's "is the drawer open" check (DrawerGlass.drawerShown: the scrim view's
# context, its getStateManager, state ALL_APPS) answers no. This round prints Nothing's
# ScrimView, who sets its colour and with which context it is made, the states' scrim colours,
# and the state manager's getters, in the CMF Phone 1's launcher (same Nothing OS 4.1).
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
SCRIM_REF = "Lcom/android/launcher3/views/ScrimView;"
STATES = "com.android.launcher3.statemanager.StateManager"
LAUNCHERS = ("com.android.launcher3.Launcher", "com.android.launcher3.uioverrides.QuickstepLauncher",
             "com.android.searchlauncher.SearchLauncher")

# One pass over the whole dump (it is too big to hold in memory): each method goes to the
# sections that want it.
SECTIONS = {
    # 1. Nothing's ScrimView, every method.
    "scrim": lambda m, b: m[0] == SCRIM or m[0].startswith(SCRIM + "$"),
    # 2. Code elsewhere that sets the scrim's colour or makes a ScrimView.
    "callers": lambda m, b: not m[0].startswith(SCRIM) and SCRIM_REF in b
        and re.search(r"setBackgroundColor|setViewBackgroundColor|getWorkspaceScrimColor|new-instance [^,]+, " + re.escape(SCRIM_REF), b) is not None,
    # 3. Each state's scrim colour.
    "colours": lambda m, b: m[1] == "getWorkspaceScrimColor",
    # 4. The state manager's getters drawerShown calls.
    "manager": lambda m, b: m[0] == STATES and m[1] in ("getState", "getCurrentStableState", "goToState"),
    # 5. How the launcher's views are made (the ScrimView's context).
    "launcher": lambda m, b: m[0] in LAUNCHERS
        and re.search(r"^(setupViews|inflateRootView|onCreate|getStateManager|getScrimView)$", m[1]) is not None,
}
GOT = {k: [] for k in SECTIONS}
for m in methods("launcher.txt"):
    b = body(m)
    for k, want in SECTIONS.items():
        if want(m, b):
            GOT[k].append(m)

print("== 1. ScrimView")
for m in GOT["scrim"]:
    show(m, 80)
print("== 2. Who sets the scrim's colour, who makes one")
for m in GOT["callers"][:30]:
    show(m, 60)
print("== 3. Each state's scrim colour")
for m in GOT["colours"]:
    show(m, 30)
print("== 4. StateManager getters")
for m in GOT["manager"]:
    show(m, 25)
print("== 5. The launcher's views: setupViews, inflateRootView, onCreate, getScrimView")
for m in GOT["launcher"]:
    show(m, 140)
print("== 6. Layouts that hold a ScrimView")
res = subprocess.run([os.environ["AAPT2"], "dump", "resources", apk], capture_output=True, text=True).stdout
for name, path in re.findall(r"resource 0x[0-9a-f]{8} (layout/\S+)\n\s*\([^)]*\) \(file\) (\S+)", res):
    out = subprocess.run([os.environ["AAPT2"], "dump", "xmltree", "--file", path, apk],
                         capture_output=True, text=True).stdout
    if "ScrimView" in out:
        print("=" * 20, name, path)
        for l in out.splitlines()[:60]:
            print("   ", l[:200])
PY
