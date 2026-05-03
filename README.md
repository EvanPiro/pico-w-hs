# hs-starter

## Raspberry Pi Pico blink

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

For an interactive shell with the Pico toolchain:

```sh
nix develop
```
# pico-w-hs
