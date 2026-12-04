#!/bin/sh
# The DATA x4 co-processor's image: gusmanb's LogicAnalyzer at the commit
# below, with patches/*.patch applied in order, built as a no_flash UF2 for
# bayctl coproc load.  Needs git, cmake, ninja, arm-none-eabi-gcc.
#
#   firmware/coproc/build.sh [out-dir]   (default: a temporary directory)
#
# The patches are GPL-3.0, like the code they change.
#
# SPDX-License-Identifier: Apache-2.0
set -eu

LA_URL=https://github.com/gusmanb/logicanalyzer.git
LA_COMMIT=b20835a6e7c414f28074ad2485c43fc2987da609   # tag v6.0.0.0
SDK_URL=https://github.com/raspberrypi/pico-sdk.git
SDK_TAG=2.2.0   # 2.0.0's images do not start on the RP2350 A4

here=$(cd "$(dirname "$0")" && pwd)
out=${1:-$(mktemp -d)}; mkdir -p "$out"; out=$(cd "$out" && pwd)
src=$out/logicanalyzer
sdk=${PICO_SDK_PATH:-$out/pico-sdk}

if [ ! -d "$sdk" ]; then
	git clone -q --depth 1 -b "$SDK_TAG" "$SDK_URL" "$sdk"
	git -C "$sdk" submodule update -q --init --depth 1 lib/tinyusb
fi

rm -rf "$src"
git init -q "$src"
git -C "$src" fetch -q --depth 1 "$LA_URL" "$LA_COMMIT"
git -C "$src" -c advice.detachedHead=false checkout -q FETCH_HEAD
git -C "$src" -c user.name=build -c user.email=build@localhost am -q --keep-cr --whitespace=nowarn "$here"/patches/*.patch

cmake -S "$src/Firmware/LogicAnalyzer_V2" -B "$out/build" -G Ninja \
	-DPICO_SDK_PATH="$sdk" -DCMAKE_BUILD_TYPE=Release >/dev/null
ninja -C "$out/build" >/dev/null
cp "$out/build/LogicAnalyzer.uf2" "$out/LogicAnalyzer.uf2"
echo "$out/LogicAnalyzer.uf2"
