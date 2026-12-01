#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (the landscape fingerprint, Dr.Essence's log of 30 November 22:38): the sensor overlay,
# laid out while the phone was going to sleep in landscape, stayed at its portrait spot for the
# whole session after the wake, so its scanning animation showed far from the sensor. This
# round prints how the overlay decides to turn (UdfpsControllerOverlay.shouldRotate and
# updateDimensions), and what lays it out again later (UdfpsController.updateOverlayParams,
# redrawOverlay, and AuthController's display listener that hands it new parameters).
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
APK=$(find fw -path '*com.android.systemui*' -name '*.apk' | head -1)
echo "System UI: $APK"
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
        print("   ", l[:220])
    if len(m[3]) > limit:
        print("    ...", len(m[3]) - limit, "more lines")
def body(m):
    return " ".join(m[3])

OVERLAY = "com.android.systemui.biometrics.UdfpsControllerOverlay"
CONTROLLER = "com.android.systemui.biometrics.UdfpsController"
AUTH = "com.android.systemui.biometrics.AuthController"

# One pass over the whole dump (it is too big to hold in memory): each method goes to the
# sections that want it.
SECTIONS = {
    # 1. How the overlay decides to turn, and where it lays itself out.
    "overlay": lambda m, b: (m[0] == OVERLAY or m[0].startswith(OVERLAY + "$"))
        and re.search(r"shouldRotate|updateDimensions|updateOverlayParams|show|hide|computeLayoutParams", m[1]) is not None,
    # 2. What lays the overlay out again: new parameters, a redraw, the going-to-sleep callbacks.
    "controller": lambda m, b: (m[0] == CONTROLLER or m[0].startswith(CONTROLLER + "$"))
        and re.search(r"updateOverlayParams|redrawOverlay|GoingToSleep|WakingUp|onScreenTurnedOn|showUdfpsOverlay|hideUdfpsOverlay", m[1]) is not None,
    # 3. Who hands the controller new parameters (the display listener, the sensor's place).
    "auth": lambda m, b: (m[0] == AUTH or m[0].startswith(AUTH + "$"))
        and ("updateOverlayParams" in b or re.search(r"updateUdfpsLocation|onDisplayChanged|updateSensorLocations", m[1]) is not None),
}
GOT = {k: [] for k in SECTIONS}
for m in methods("systemui.txt"):
    b = body(m)
    for k, want in SECTIONS.items():
        if want(m, b):
            GOT[k].append(m)

print("== 1. UdfpsControllerOverlay: turning and laying out")
for m in GOT["overlay"]:
    show(m, 200)
print("== 2. UdfpsController: what lays the overlay out again")
for m in GOT["controller"]:
    show(m, 120)
print("== 3. AuthController: the display listener and new parameters")
for m in GOT["auth"][:20]:
    show(m, 120)
PY
