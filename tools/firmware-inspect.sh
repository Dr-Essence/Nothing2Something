#!/bin/bash
# Run by .github/workflows/firmware-inspect.yml: unpacks one build and prints what is asked of
# it to the job's log (the development session cannot reach the artifact storage).
# Now (glass folders cut while opening, the Phone (2) tester's video of 3 December): the
# module draws the folder's glass into a layer the size of the folder (FolderGlass.kt), and
# in the video the glass stops flat at the open folder's bottom edge in every frame of the
# opening and closing, while Nothing's shape heads for the folder icon below it. This round
# prints how Nothing's folder background sizes its shape: the type of Folder.mBackground,
# every method of that class, and every method elsewhere that calls into it (the open and
# close animations).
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

FOLDER = "com.android.launcher3.folder.Folder"

# 1. The type of Folder.mBackground (and the folder's other fields, for context).
fields = {}
cur = None
section = None
fname = None
with open("launcher.txt", errors="replace") as f:
    for line in f:
        d = re.match(r"\s*Class descriptor\s*:\s*'L([^;]+);'", line)
        if d:
            cur = d.group(1).replace("/", ".")
            continue
        if cur != FOLDER:
            continue
        if "Instance fields" in line:
            section = "instance"
            continue
        if "Direct methods" in line or "Virtual methods" in line:
            section = None
            continue
        if section:
            n = re.match(r"\s*name\s*:\s*'([^']+)'", line)
            if n:
                fname = n.group(1)
                continue
            t = re.match(r"\s*type\s*:\s*'([^']+)'", line)
            if t and fname:
                fields[fname] = t.group(1)
                fname = None
print("== 1. Folder's instance fields")
for k, v in fields.items():
    print("   ", k, v)
bg = fields.get("mBackground", "")
BG = bg[1:-1].replace("/", ".") if bg.startswith("L") else ""
print("background class:", BG or "NOT FOUND")

GOT_BG, GOT_USERS = [], []
for m in methods("launcher.txt"):
    if not BG:
        break
    if m[0] == BG or m[0].startswith(BG + "$"):
        GOT_BG.append(m)
    elif ("L" + BG.replace(".", "/") + ";.") in body(m):
        GOT_USERS.append(m)
print("== 2. Every method of the background class")
for m in GOT_BG:
    show(m, 140)
print("== 3. Methods elsewhere that call into it")
for m in GOT_USERS[:40]:
    show(m, 160)
PY
