#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (0.70.67):
#  1. framework.jar: how Android lays a window out beside the camera (WindowLayout.computeFrames)
#     and what edge-to-edge enforcement does to a window's cutout mode (PhoneWindow,
#     ViewRootImpl), for Full-screen apps' per-app "Camera area".
#  2. services.jar: ActivityManagerService.killBackgroundProcesses and the process kill it
#     makes, for restarting an app LSPosed just added to the module's scope.
#  3. The launcher: what Nothing's card host does before it asks the launcher to reload its
#     widget list (com.nothing.cardhost.f$e.handleMessage, card.z.i0 and d1), for the empty
#     pages after a reboot (0.70.66's log: 32 of 34 reloads after boot came from there).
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
dump $(find fw -path '*com.nothing.launcher*' -name '*.apk') > launcher.txt
python3 - <<'PY'
import re
head = re.compile(r"^\s*[0-9a-f]+:\s+\|\[[0-9a-f]+\] (\S+)\.([^.:]+):(\S+)\s*$")
def methods(path):
    """Yields each method of a dexdump listing as [class, name, signature, lines], one at a
    time: framework.jar's listing is far too large to hold in memory at once."""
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
def name(m):
    return m[0] + "." + m[1] + ":" + m[2]
edge = re.compile(r"\.m?[Ee]dgeToEdge\w*:")
def sets_cutout(m):
    return any("iput" in l and "WindowManager$LayoutParams;.layoutInDisplayCutoutMode" in l
               for l in m[3])

# 1. framework.jar
compute, edge_readers, cutout_setters, full = [], [], [], []
count = 0
for m in methods("framework.txt"):
    count += 1
    reads_edge = any(edge.search(l) for l in m[3])
    sets = sets_cutout(m)
    if m[0] == "android.view.WindowLayout" and m[1] == "computeFrames":
        compute.append(m)
    if reads_edge:
        edge_readers.append(name(m))
    if sets:
        cutout_setters.append(name(m))
    if m[0] in ("com.android.internal.policy.PhoneWindow", "android.view.ViewRootImpl",
                "android.view.WindowLayout", "android.view.WindowManager$LayoutParams") and (
            reads_edge or sets):
        full.append(m)
print("== framework.jar:", count, "methods")
print("== 1a. WindowLayout.computeFrames")
for m in compute:
    show(m, 900)
print("== 1b. methods that read PhoneWindow.mEdgeToEdgeEnforced or any *EdgeToEdge* field")
for n in edge_readers:
    print("   ", n)
print("== 1c. framework methods that set a window's layoutInDisplayCutoutMode")
for n in cutout_setters:
    print("   ", n)
print("== 1d. those of them in PhoneWindow, ViewRootImpl, WindowLayout and LayoutParams")
for m in full:
    if m[1] == "generateLayout":
        # Long: only the parts around the cutout mode and edge-to-edge.
        print("=" * 20, name(m), "(excerpts)")
        for i, l in enumerate(m[3]):
            if "layoutInDisplayCutoutMode" in l or re.search(r"[Ee]dgeToEdge", l):
                for x in m[3][max(0, i - 12): i + 4]:
                    print("   ", x[:200])
                print("    --")
    else:
        show(m, 300)

# 2. services.jar
count = 0
print("== 2. ActivityManagerService.killBackgroundProcesses and ProcessList.killPackageProcessesLSP")
for m in methods("services.txt"):
    count += 1
    if (m[0], m[1]) in (("com.android.server.am.ActivityManagerService", "killBackgroundProcesses"),
                        ("com.android.server.am.ProcessList", "killPackageProcessesLSP")):
        show(m, 400)
print("== services.jar:", count, "methods")

# 3. the launcher
card, senders = [], []
count = 0
for m in methods("launcher.txt"):
    count += 1
    if (m[0], m[1]) in (("com.nothing.cardhost.f$e", "handleMessage"),
                        ("com.nothing.launcher.card.z", "i0"),
                        ("com.nothing.launcher.card.z", "d1")):
        card.append(m)
    elif m[0] != "com.nothing.cardhost.f$e" and any("Lcom/nothing/cardhost/f$e;" in l for l in m[3]):
        senders.append(m)
print("== launcher:", count, "methods")
print("== 3. Nothing's card host before a widget list reload")
for m in card:
    show(m, 220)
print("== 3b. who uses com.nothing.cardhost.f$e")
for m in senders:
    show(m, 120)
PY
