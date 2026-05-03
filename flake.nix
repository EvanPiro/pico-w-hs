{
  description = "Haskell starter flake";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    pico-sdk-src = {
      url = "git+https://github.com/raspberrypi/pico-sdk?ref=master&rev=a1438dff1d38bd9c65dbd693f0e5db4b9ae91779&submodules=1";
      flake = false;
    };
  };

  outputs = inputs@{ flake-parts, nixpkgs, pico-sdk-src, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = nixpkgs.lib.systems.flakeExposed;

      perSystem = { pkgs, self', ... }:
        let
          hsStarterSrc = pkgs.haskellPackages.callCabal2nix "hs-starter" ./. { };
          hsStarter = pkgs.haskell.lib.dontCheck hsStarterSrc;
          picoSdkPath = "${pico-sdk-src}";
          picoToolchainPath = pkgs.gcc-arm-embedded;
          mkPicoBlink = { pname, src, binaryName }:
            pkgs.stdenv.mkDerivation {
              inherit pname src;
              version = "0.1.0";

              nativeBuildInputs = with pkgs; [
                cmake
                ninja
                gcc-arm-embedded
                python3
              ];

              dontConfigure = true;

              buildPhase = ''
                runHook preBuild

                cmake -S . -B build/${binaryName} -G Ninja \
                  -DPICO_SDK_PATH="${picoSdkPath}" \
                  -DPICO_TOOLCHAIN_PATH="${picoToolchainPath}" \
                  -DPICO_BOARD=pico_w \
                  -DPICO_PLATFORM=rp2040 \
                  -Dpicotool_DIR="${pkgs.picotool}/lib/cmake/picotool" \
                  -DCMAKE_BUILD_TYPE=Release

                cmake --build build/${binaryName}

                runHook postBuild
              '';

              installPhase = ''
                runHook preInstall

                mkdir -p "$out"
                cp build/${binaryName}/${binaryName}.uf2 "$out/"
                cp build/${binaryName}/${binaryName}.elf "$out/"

                runHook postInstall
              '';
            };
          blinkSource = pkgs.runCommand "pico-blink-src" { } ''
            mkdir -p "$out"

            cat > "$out/CMakeLists.txt" <<'EOF'
            cmake_minimum_required(VERSION 3.21)

            if (NOT PICO_SDK_PATH AND DEFINED ENV{PICO_SDK_PATH})
              set(PICO_SDK_PATH $ENV{PICO_SDK_PATH})
            endif()

            include(''${PICO_SDK_PATH}/external/pico_sdk_import.cmake)

            project(blink C CXX ASM)

            set(CMAKE_C_STANDARD 11)
            set(CMAKE_CXX_STANDARD 17)

            pico_sdk_init()

            add_executable(blink
              main.c
            )

            target_link_libraries(blink
              pico_stdlib
              pico_cyw43_arch_none
            )

            pico_enable_stdio_uart(blink 0)
            pico_enable_stdio_usb(blink 0)

            target_compile_definitions(blink PRIVATE
              PICO_DEFAULT_LED_PIN=CYW43_WL_GPIO_LED_PIN
            )

            if (PICO_CYW43_SUPPORTED)
              target_compile_definitions(blink PRIVATE
                BLINK_USE_CYW43=1
              )
            endif()

            target_include_directories(blink PRIVATE
              ''${PICO_SDK_PATH}/src/rp2_common/pico_cyw43_arch/include
            )

            pico_add_extra_outputs(blink)
            EOF

            cat > "$out/main.c" <<'EOF'
            #include "pico/cyw43_arch.h"
            #include "pico/stdlib.h"

            int main(void) {
            #if BLINK_USE_CYW43
                if (cyw43_arch_init()) {
                    return 1;
                }
            #else
                const uint led_pin = PICO_DEFAULT_LED_PIN;

                gpio_init(led_pin);
                gpio_set_dir(led_pin, GPIO_OUT);
            #endif

                while (true) {
            #if BLINK_USE_CYW43
                    cyw43_arch_gpio_put(CYW43_WL_GPIO_LED_PIN, 1);
            #else
                    gpio_put(led_pin, 1);
            #endif
                    sleep_ms(1000);
            #if BLINK_USE_CYW43
                    cyw43_arch_gpio_put(CYW43_WL_GPIO_LED_PIN, 0);
            #else
                    gpio_put(led_pin, 0);
            #endif
                    sleep_ms(1000);
                }
            }
            EOF
          '';
          blinkHsSource = pkgs.runCommand "pico-blink-hs-src" { } ''
            ${hsStarter}/bin/hs-starter --emit-blink-hs "$out" "${picoSdkPath}"
          '';
          blink = mkPicoBlink {
            pname = "pico-blink";
            src = blinkSource;
            binaryName = "blink";
          };
          blinkHs = mkPicoBlink {
            pname = "pico-blink-hs";
            src = blinkHsSource;
            binaryName = "blink_hs";
          };
          mkFlash = { name, package, uf2Name }:
            pkgs.writeShellApplication {
              inherit name;
              runtimeInputs = with pkgs; [ coreutils ];
              text = ''
                set -euo pipefail

                uf2="${package}/${uf2Name}"
                mountpoint="''${PICO_MOUNTPOINT:-/Volumes/RPI-RP2}"
                target="$mountpoint/$(basename "$uf2")"

                if [ ! -d "$mountpoint" ]; then
                  echo "Pico mass-storage volume not found at $mountpoint." >&2
                  echo "Hold BOOTSEL while plugging in the Pico, or set PICO_MOUNTPOINT." >&2
                  exit 1
                fi

                cp "$uf2" "$target"
                sync
                echo "Flashed $uf2 to $target"
              '';
            };
          flash = mkFlash {
            name = "flash-pico-blink";
            package = self'.packages.blink;
            uf2Name = "blink.uf2";
          };
          flashHs = mkFlash {
            name = "flash-pico-blink-hs";
            package = self'.packages.blink-hs;
            uf2Name = "blink_hs.uf2";
          };
        in
        {
          packages.default = hsStarter;
          packages.blink = blink;
          packages.blink-hs = blinkHs;

          checks.default = pkgs.haskell.lib.doCheck hsStarterSrc;
          checks.blink = blink;
          checks.blink-hs = blinkHs;

          apps.default = {
            type = "app";
            program = "${hsStarter}/bin/hs-starter";
          };
          apps.flash = {
            type = "app";
            program = "${flash}/bin/flash-pico-blink";
          };
          apps.flash-hs = {
            type = "app";
            program = "${flashHs}/bin/flash-pico-blink-hs";
          };

          devShells.default = pkgs.mkShell {
            packages = with pkgs; [
              ghc
              cabal-install
              haskell-language-server
              cmake
              ninja
              gcc-arm-embedded
              pico-sdk
              picotool
              python3
            ];

            env.PICO_SDK_PATH = picoSdkPath;
            env.PICO_TOOLCHAIN_PATH = picoToolchainPath;
            env.PICO_PLATFORM = "rp2040";
            env.PICO_BOARD = "pico_w";
          };
        };
    };
}
