# SPDX-License-Identifier: Apache-2.0
#
# The hub's board memory (src/memory.c) on native_sim: messages from made-up
# nodes, what the hub sends back, the records in ZMS on the simulated flash:
# ztest.

cmake_minimum_required(VERSION 3.20.0)

set(HUB ${CMAKE_CURRENT_SOURCE_DIR}/../..)
# Same Kconfig options as the real application (CONFIG_HUB_*)
set(KCONFIG_ROOT ${HUB}/Kconfig)
# The rack protocol and the headers hub.h includes
list(APPEND ZEPHYR_EXTRA_MODULES ${HUB}/../..)

find_package(Zephyr REQUIRED HINTS $ENV{ZEPHYR_BASE})
project(hub_memory)

target_include_directories(app PRIVATE ${HUB}/src)
target_sources(app PRIVATE
  src/main.c
  ${HUB}/src/memory.c
)
