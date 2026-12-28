# Garmin watch app (Connect IQ)

The phone remote for the Forerunner 965 (other round 5-button watches should only need
adding to `manifest.xml`).

It is a Connect IQ *music app* (audio content provider) that never plays anything on the
watch: pick it as the watch's Music App, and the music hot key (a hold you assign, e.g. hold
Start) opens it, also during an activity. Because it offers no watch content, the system never starts its own
player and always shows our "playback configuration" view, which is the phone remote.

- Up / Down = previous / next in skip mode, volume up / down in volume mode (the icons
  beside them show which)
- Back = switch between skip mode and volume mode (short buzz); the app remembers the mode
  the next time it opens
- hold Back = leave the app (so does swiping right)
- Start = play/pause (after 0.35 s, waiting for a second press)
- double-press Start = switch source (short buzz)

The light button (top left) would be the natural mode switch, but the watch never passes it
to an app, so Back does it. Holding Start does nothing in the app: it's meant to be the hot
key that opens it, and a Connect IQ app can't stop a hot key. Holding Up or Down is the same
as pressing it, so hot keys on those holds don't clash with the app.

## Build and simulate

    nix develop .#garmin
    garmin-build            # garmin/bin/music.prg, to sideload
    garmin-build beta       # garmin/bin/music-beta.iq, to upload as a store beta
    garmin-build demo       # garmin/bin/demo.prg, sample state for screenshots

The demo build is the same app with sample state and no phone traffic. `garmin-sim` runs
the simulator headless (Xvfb + openbox). Without `MEDIA=config` the simulator opens a
music app in the system player ("No Media"):

    garmin-sim start
    MEDIA=config garmin-sim run garmin/bin/demo.prg   # restarts the simulator, opens the remote
    garmin-sim press up 1500         # hold Up for 1.5 s (enter|up|down|esc)
    garmin-sim shot w.png            # the watch screen only
    garmin-sim stop

The developer key is any 4096-bit RSA key in PKCS#8 DER:

    openssl genrsa 4096 | openssl pkcs8 -topk8 -outform DER \
      -nocrypt -out ~/.Garmin/developer_key.der

To sideload onto the watch, copy `garmin/bin/music.prg` to `GARMIN/Apps/` over USB
(`mtp-sendfile garmin/bin/music.prg /GARMIN/Apps`: the destination is the folder), then
select Music Controller as the Music App in the watch's music settings. A sideloaded app
can't be deleted over USB; uninstall it with the Connect IQ store app on the watch
(Installed).

### Without a cable: a Connect IQ store beta

A beta is visible only to your account and installs over Bluetooth through the Connect IQ
phone app; later uploads reach the watch when it syncs (usually quickly, sometimes hours).
Garmin requires a beta to have its own app id, so `garmin-build beta` builds the same app
under the id in `scripts/garmin-build`; the phone talks to both ids.

1. Once, by hand: `garmin-build beta`, then upload `garmin/bin/music-beta.iq` on the
   developer dashboard (apps.garmin.com/en-US/developer/dashboard) with "Beta App" ticked
   (cover and screen images: `garmin/store/`).
   Put its store id in `scripts/garmin-build` (`BETA_STORE_ID`; `scripts/ciq-upload apps`
   lists it). Install it from the Connect IQ phone app; pick it as the watch's Music App.
2. Every update after that: `garmin-build beta --upload` builds and uploads the next version
   (`scripts/ciq-upload`, which makes the dashboard's own calls: Garmin has no upload API).
   Or from caos, with no local SDK: run `caos/garmin-beta` (`caos/README.md`, "Garmin").

`ciq-upload` needs the dashboard session from your browser: on the dashboard's Uploaded
Apps page, developer tools, Network, the `…/developers/<id>/apps` request, Copy as cURL
(bash); then `wl-paste > .ciq-upload/curl.txt` and
`scripts/ciq-upload cookies < .ciq-upload/curl.txt`. Don't paste it into a terminal: lines
over 4095 characters get cut, and the session cookie comes last. It is kept in the
git-ignored `.ciq-upload/`. The session lasts about two weeks; when uploads say "signed
out", copy it again.

Every upload must be signed with the same developer key: back up
`~/.Garmin/developer_key.der`.

## SDK

The Connect IQ SDK and device files live in `~/.Garmin/ConnectIQ` (override with
`CIQ_HOME`). They are fetched once with
[connect-iq-sdk-manager-cli](https://github.com/lindell/connect-iq-sdk-manager-cli)
(device files need a Garmin login) and pinned as one tarball:

    connect-iq-sdk-manager agreement accept
    connect-iq-sdk-manager login
    connect-iq-sdk-manager sdk set 9.3.1
    connect-iq-sdk-manager device download \
      --device fr965 --include-fonts

## Protocol (Connect IQ app messages)

App id `5095256457c1437ca07e4edae9ea881c` (`manifest.xml`; must match
`android/.../GarminBridge.kt`).

Phone -> watch: a dictionary, any subset of

| key     | type    | meaning                          |
|---------|---------|----------------------------------|
| title   | string  | track title                      |
| artist  | string  | artist                           |
| source  | string  | name of the selected media app   |
| playing | boolean | playing (vs paused/stopped)      |
| volume  | number  | music volume, percent 0-100      |

Watch -> phone: a bare number, the same commands as the Pebble
(`watch/PROTOCOL.md`): 0 refresh, 1 play/pause, 2 next, 3 prev, 4 vol+, 5 vol-,
6 next source. The watch sends refresh when it starts, if a phone is connected.

## End to end against the simulator

The phone app can talk to the simulator over adb instead of to a watch through Garmin
Connect (an Android emulator works: `emu-start`, see the top-level README):

    cd android && ./gradlew installDebug -Pgarmin.tethered=true
    adb shell am start -n com.example.musiccontroller/.MainActivity
    adb forward tcp:7381 tcp:7381
    MEDIA=config CONNECT=1 garmin-sim run garmin/bin/music.prg   # the normal build

`adb logcat -s GarminBridge` shows each command the phone receives. Rebuild without
`-Pgarmin.tethered=true` before installing on a real phone.
