# Raspberry Pi Pico blink

Build the UF2 image:

```sh
nix build .#blink
```

That produces `result/blink.uf2`.

Flash it to a Pico in BOOTSEL mode:

```sh
nix run .#flash
```

By default the flasher copies to `/Volumes/RPI-RP2`. Override that with
`PICO_MOUNTPOINT` if your system mounts the Pico somewhere else.

## Haskell-authored blink

Build the alternate UF2 where the blink behavior is authored in Haskell and
code-generated into Pico C:

```sh
nix build .#blink-hs
```

Flash that variant:

```sh
nix run .#flash-hs
```

The Haskell-side blink description currently lives in `src/Lib.hs` as
`blinkLoop`.

This is not a native Haskell runtime on the Pico W. The board still runs C
firmware; Haskell is used on the host to generate the Pico source code that is
then compiled with the Pico SDK.

For an interactive shell with the Pico toolchain:

```sh
nix develop
```
# pico-w-hs
