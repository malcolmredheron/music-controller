# music-controller

Android media controller (like the lock-screen player) plus Pebble and Garmin watch companions.

- `android/app` – the phone app; `android/testplayer` – fake media sources for the emulator
- `watch/` – Pebble C app; protocol in `watch/PROTOCOL.md`
- `garmin/` – Garmin Connect IQ app (Forerunner 965); see `garmin/README.md`
- `caos/` – the Android, Pebble and Garmin builds in caos, and the Garmin store beta upload; see `caos/README.md`
- `scripts/` – `emu-start`, `emu-install`, `emu-shot` (Android emulator, needs /dev/kvm); `pebble-setup`; `garmin-build`, `garmin-sim`

## Android
    nix develop
    emu-start && emu-install && emu-shot shot.png

## Garmin
    nix develop .#garmin              # see garmin/README.md

## Pebble
    nix develop .#pebble
    pebble-setup                      # once
    cd watch && pebble build
    pebble install --emulator basalt && pebble screenshot --emulator basalt w.png
    pebble emu-button push up --emulator basalt    # hold a button; `release` lets go
    pebble kill                                    # stop the emulator

If the emulator never finishes booting, its saved flash image is corrupt: `pebble wipe`.

The phone app reaches the watch through the Pebble phone app (PebbleKit), so a real
phone + watch (or Pebble phone app on the emulator) is needed to test the link end to end.
