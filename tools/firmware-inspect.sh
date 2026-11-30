#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (the landscape fingerprint, Dr.Essence's log of 30 November 22:42): how Nothing's two
# sensor layers are made. In that log every landscape unlock failed when Nothing had created its
# layers while the screen was already turned, and the two landscape unlocks on record that worked
# (8 and 29 November) had them created in portrait. So: what NTUdfpsIlluminationController (the
# dot that lights the sensor) and NTUdfpsDimLayerController (the dim around it) read when they
# create and draw their layers (their display size, the sensor's place), where those values come
# from, and who calls createSurface and showSurface, and when.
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

BIO = "com.nothing.systemui.biometrics."
LAYERS = (BIO + "NTUdfpsIlluminationController", BIO + "NTUdfpsDimLayerController")
LAYER_REFS = ("Lcom/nothing/systemui/biometrics/NTUdfpsIlluminationController;",
              "Lcom/nothing/systemui/biometrics/NTUdfpsDimLayerController;")

# One pass over the whole dump (it is too big to hold in memory): each method goes to the
# sections that want it.
SECTIONS = {
    # 1. Every method of the two layer controllers, in full.
    "layers": lambda m, b: m[0] in LAYERS or any(m[0].startswith(c + "$") for c in LAYERS),
    # 2. Other biometrics classes about the dot, the dim or HBM (names and first lines).
    "related": lambda m, b: m[0].startswith(BIO) and m[0] not in LAYERS
        and not any(m[0].startswith(c + "$") for c in LAYERS)
        and re.search(r"Illumination|DimLayer|Hbm|HBM|Dot", m[0]) is not None,
    # 3. Who creates, shows, hides or updates the two layers, outside their own classes.
    "callers": lambda m, b: m[0] not in LAYERS
        and not any(m[0].startswith(c + "$") for c in LAYERS)
        and any(r + "." in b for r in LAYER_REFS),  # dexdump writes Lcls;.method:
}
GOT = {k: [] for k in SECTIONS}
for m in methods("systemui.txt"):
    b = body(m)
    for k, want in SECTIONS.items():
        if want(m, b):
            GOT[k].append(m)

print("== 1. The two sensor layer controllers, every method")
for m in GOT["layers"]:
    show(m, 260)
print("== 2. Other biometrics classes about the dot, the dim or HBM")
for m in GOT["related"][:60]:
    show(m, 40)
print("== 3. Calls into the two controllers from elsewhere")
for m in GOT["callers"][:40]:
    show(m, 140)

# 4. The controllers' fields, from each class's header in the listing.
print("== 4. The controllers' fields")
want = {"L" + c.replace(".", "/") + ";" for c in LAYERS}
printing = False
with open("systemui.txt", errors="replace") as f:
    for line in f:
        if line.startswith("Class #"):
            printing = False
        m = re.match(r"\s*Class descriptor\s*:\s*'(\S+)'", line)
        if m:
            printing = m.group(1) in want
            if printing:
                print("=" * 20, m.group(1))
        if printing:
            if re.match(r"\s*(Direct|Virtual) methods", line):
                printing = False
                continue
            s = line.rstrip()
            if re.search(r"name\s*:|type\s*:|Instance fields|Static fields|Superclass|Interfaces", s):
                print("   ", s.strip()[:200])
PY
