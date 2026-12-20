#!/usr/bin/env bash
# Run the electronics generator inside the official KiCad Docker image.
#
#   tools/kicad.sh bay-node                 # schematic + placed PCB + ERC/DRC
#   tools/kicad.sh bay-node --route         # + Freerouting (Java, in eclipse-temurin:25-jre)
#   tools/kicad.sh bay-node --route --fab   # + gerbers, CPL, BOM, PDF, renders, STEP/GLB
#   tools/kicad.sh bay-node --ses [--fab]   # re-import the last Freerouting session (no re-route)
#   tools/kicad.sh bay-node --tidy [--fab]  # straighten the routed PCB's router tracks as after --ses (no re-route)
#   tools/kicad.sh bay-node --clean [--fab] # take its antennas off (dead ends, doubles, slivers; no re-route)
#   tools/kicad.sh bay-node --rules         # its rules from the design (.kicad_dru, DRC settings, footprint keep-outs), DRC
#   tools/kicad.sh bay-node --dsn           # placed PCB + build/<board>.dsn, no routing (tools/route_farm.py)
#   tools/kicad.sh bay-node --check [--fab] # ERC + read-only DRC of the PCB as it is (CI), + fab outputs
#   tools/kicad.sh bay-node --fab           # same as --check --fab
#   --outdir=DIR, --routed=FILE are passed to build_board.py (a candidate's copy of the project);
#   KICAD_NAME names the container; PCBGEN_DSN_PLANES=kicad keeps KiCad's own plane outlines in the DSN;
#   X4V2_LAYERS overrides the DATA x4 v2's configured 4 layers (6 builds the HS review's stack-up);
#   FR_OPT_THREADS=1: Freerouting's optimizer on one thread, the same board every time (by default it takes
#   every core and is faster, but not repeatable: on the DATA x4 v2, one thread is 33 min of a 40 min run);
#   PASSES: Freerouting's passes, 20 by default (Zeppa's best was at pass 14, the DATA x4's at pass 20).
#   Freerouting runs with one line patched: it no longer recomputes the whole board's statistics every
#   10 routed items for a progress report (68 % of its time); same session, 1.8x faster.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
IMAGE="${KICAD_IMAGE:-kicad/kicad:10.0-full}"
JRE="${JRE_IMAGE:-eclipse-temurin:25-jre}"
FR_VER=2.5.0
FR_JAR="$REPO/.cache/freerouting/freerouting-$FR_VER.jar"
FR_FAST="$REPO/.cache/freerouting/freerouting-$FR_VER-fast.jar"
JDK="${JDK_IMAGE:-eclipse-temurin:25-jdk}"
BOARD="$1"; shift
ROUTE=0; SES=0; TIDY=0; CLEAN=0; CHECK=0; DSN=0; RULES=0; FAB=""; EXTRA=""
for a in "$@"; do case "$a" in
  --route) ROUTE=1 ;; --ses) SES=1 ;; --tidy) TIDY=1 ;; --clean) CLEAN=1 ;; --check) CHECK=1 ;; --dsn) DSN=1 ;; --fab) FAB="--fab" ;;
  --rules) RULES=1 ;;
  --outdir=*|--routed=*) EXTRA="$EXTRA $a" ;;
  *) echo "unknown option: $a" >&2; exit 2 ;;
esac; done
if command -v cygpath >/dev/null 2>&1; then MOUNT="$(cygpath -m "$REPO")"; export MSYS_NO_PATHCONV=1; else MOUNT="$REPO"; fi

kicad() {
  docker run --rm ${KICAD_NAME:+--name "$KICAD_NAME"} -v "$MOUNT:/work" -w /work -e HOME=/tmp -e PCBGEN_DSN_PLANES -e X4V2_LAYERS "$IMAGE" sh -c     "mkdir -p /tmp/.config/kicad/10.0 && cp /usr/share/kicad/template/sym-lib-table /usr/share/kicad/template/fp-lib-table /tmp/.config/kicad/10.0/ && python3 electronics/tools/build_board.py $* $EXTRA"
}

if [ "$ROUTE" = 1 ]; then
  if [ ! -f "$FR_JAR" ]; then
    mkdir -p "$(dirname "$FR_JAR")"
    curl -sSL -o "$FR_JAR" "https://github.com/freerouting/freerouting/releases/download/v$FR_VER/freerouting-$FR_VER.jar"
  fi
  if [ ! -f "$FR_FAST" ]; then
    # The release jar, with AutoroutePassRunner recompiled: its progress interval read from fr.progressInterval.
    curl -fsSL -o "$REPO/.cache/freerouting/AutoroutePassRunner-$FR_VER.java" \
      "https://raw.githubusercontent.com/freerouting/freerouting/v$FR_VER/src/main/java/app/freerouting/autoroute/pipeline/AutoroutePassRunner.java"
    docker run --rm -v "$MOUNT/.cache/freerouting:/fr" -w /tmp "$JDK" sh -c "set -e
      sed 's/>= BatchAutorouter.PROGRESS_STATISTICS_ITEM_INTERVAL)/>= Integer.getInteger(\"fr.progressInterval\", BatchAutorouter.PROGRESS_STATISTICS_ITEM_INTERVAL))/' /fr/AutoroutePassRunner-$FR_VER.java > AutoroutePassRunner.java
      grep -q fr.progressInterval AutoroutePassRunner.java
      javac -nowarn -proc:none -cp /fr/freerouting-$FR_VER.jar -d out AutoroutePassRunner.java
      cp /fr/freerouting-$FR_VER.jar fast.jar
      (cd out && jar uf ../fast.jar app/freerouting/autoroute/pipeline/AutoroutePassRunner*.class)
      mv fast.jar /fr/freerouting-$FR_VER-fast.jar"
  fi
  kicad "$BOARD" --dsn
  PASSES="${PASSES:-20}"
  docker run --rm -v "$MOUNT:/work" -w "/work/electronics/$BOARD/build" "$JRE" sh -c     "java -Dfr.progressInterval=1000000000 -jar /work/.cache/freerouting/freerouting-$FR_VER-fast.jar --gui.enabled=false -da -de $BOARD.dsn -do $BOARD.ses --router.autorouter.max_passes=$PASSES ${FR_OPT_THREADS:+--router.optimizer.max_threads=$FR_OPT_THREADS} > freerouting.log 2>&1; grep -E 'Auto-routing stage completed|unrouted connections' freerouting.log | tail -8"
  kicad "$BOARD" --ses $FAB
elif [ "$DSN" = 1 ]; then
  kicad "$BOARD" --dsn
elif [ "$RULES" = 1 ]; then
  kicad "$BOARD" --rules
elif [ "$SES" = 1 ]; then
  kicad "$BOARD" --ses $FAB
elif [ "$TIDY" = 1 ]; then
  kicad "$BOARD" --tidy $FAB
elif [ "$CLEAN" = 1 ]; then
  kicad "$BOARD" --clean $FAB
elif [ "$CHECK" = 1 ] || [ -n "$FAB" ]; then
  kicad "$BOARD" --check $FAB
else
  kicad "$BOARD"
fi

# An output regenerated with new bytes for the same content (a date, a render's noise) goes back to the committed
# one: outputs are committed with the change that alters them, never for a date (tools/keep_unchanged.py)
if [ -n "$FAB" ]; then
  PY=""
  COMMON="$(git -C "$MOUNT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
  for p in "${PYTHON:-}" "$REPO/.venv/bin/python" "$REPO/.venv/Scripts/python.exe" \
           "${COMMON%/.git}/.venv/bin/python" "${COMMON%/.git}/.venv/Scripts/python.exe" python3 python; do
    if [ -n "$p" ] && "$p" -c "import PIL" >/dev/null 2>&1; then PY="$p"; break; fi
  done
  if [ -n "$PY" ]; then
    "$PY" "$MOUNT/tools/keep_unchanged.py" "$MOUNT/electronics/$BOARD"
  else
    echo "keep_unchanged: no Python with Pillow (set PYTHON=...): unchanged outputs not restored"
  fi
fi
