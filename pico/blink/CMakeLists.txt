cmake_minimum_required(VERSION 3.21)

if (NOT PICO_SDK_PATH AND DEFINED ENV{PICO_SDK_PATH})
  set(PICO_SDK_PATH $ENV{PICO_SDK_PATH})
endif()

include(${PICO_SDK_PATH}/external/pico_sdk_import.cmake)

project(blink C CXX ASM)

set(CMAKE_C_STANDARD 11)
set(CMAKE_CXX_STANDARD 17)

pico_sdk_init()

add_executable(blink
  main.c
)

target_link_libraries(blink pico_stdlib)

pico_enable_stdio_uart(blink 0)
pico_enable_stdio_usb(blink 0)

pico_add_extra_outputs(blink)
