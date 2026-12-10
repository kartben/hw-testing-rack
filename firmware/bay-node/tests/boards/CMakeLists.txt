# SPDX-License-Identifier: Apache-2.0
#
# The node's board targets (src/boards.c) on native_sim: a DATA x4's four
# ports and the USB devices in them stubbed (src/main.c), the records in ZMS
# on the simulated flash: ztest.

cmake_minimum_required(VERSION 3.20.0)

set(BAY ${CMAKE_CURRENT_SOURCE_DIR}/../..)
# Same Kconfig options and devicetree bindings as the real application
set(KCONFIG_ROOT ${BAY}/Kconfig)
list(APPEND ZEPHYR_EXTRA_MODULES ${BAY}/../..)

find_package(Zephyr REQUIRED HINTS $ENV{ZEPHYR_BASE})
project(bay_boards)

target_include_directories(app PRIVATE ${BAY}/src)
target_sources(app PRIVATE
  src/main.c
  ${BAY}/src/boards.c
)
