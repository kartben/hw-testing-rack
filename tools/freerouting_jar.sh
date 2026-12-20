#!/usr/bin/env bash
# Fetch Freerouting's release jar into .cache/freerouting and build its fast copy next to it
# (tools/kicad.sh --route and tools/route_farm.py call this).  The fast jar is the release jar with
# AutoroutePassRunner recompiled in eclipse-temurin's JDK: its progress interval read from fr.progressInterval.
# Freerouting otherwise recomputes the whole board's statistics every 10 routed items for a progress
# report, 68 % of its time on Zeppa; run it with -Dfr.progressInterval=1000000000: the same session, 1.8x faster.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
FR_VER="${FR_VER:-2.5.0}"
JDK="${JDK_IMAGE:-eclipse-temurin:25-jdk}"
DIR="$REPO/.cache/freerouting"
if command -v cygpath >/dev/null 2>&1; then MOUNT="$(cygpath -m "$DIR")"; export MSYS_NO_PATHCONV=1; else MOUNT="$DIR"; fi
mkdir -p "$DIR"
if [ ! -f "$DIR/freerouting-$FR_VER.jar" ]; then
  curl -fsSL -o "$DIR/freerouting-$FR_VER.jar" \
    "https://github.com/freerouting/freerouting/releases/download/v$FR_VER/freerouting-$FR_VER.jar"
fi
if [ ! -f "$DIR/freerouting-$FR_VER-fast.jar" ]; then
  curl -fsSL -o "$DIR/AutoroutePassRunner-$FR_VER.java" \
    "https://raw.githubusercontent.com/freerouting/freerouting/v$FR_VER/src/main/java/app/freerouting/autoroute/pipeline/AutoroutePassRunner.java"
  docker run --rm -v "$MOUNT:/fr" -w /tmp "$JDK" sh -c "set -e
    sed 's/>= BatchAutorouter.PROGRESS_STATISTICS_ITEM_INTERVAL)/>= Integer.getInteger(\"fr.progressInterval\", BatchAutorouter.PROGRESS_STATISTICS_ITEM_INTERVAL))/' /fr/AutoroutePassRunner-$FR_VER.java > AutoroutePassRunner.java
    grep -q fr.progressInterval AutoroutePassRunner.java
    javac -nowarn -proc:none -cp /fr/freerouting-$FR_VER.jar -d out AutoroutePassRunner.java
    cp /fr/freerouting-$FR_VER.jar fast.jar
    (cd out && jar uf ../fast.jar app/freerouting/autoroute/pipeline/AutoroutePassRunner*.class)
    mv fast.jar /fr/freerouting-$FR_VER-fast.jar"
fi
