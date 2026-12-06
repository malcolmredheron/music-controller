# Phone <-> watch protocol (AppMessage)

App UUID: `6f1d0b3e-6a52-4c0e-9d0e-3b1f5f6a2c11` (in `package.json`; the Android side must match).
Message keys are declared in `package.json`; the Android side uses the same names/ids
(ids are assigned in declaration order starting at 10000: TITLE=10000 ... COMMAND=10005, POSITION=10006, DURATION=10007).

Phone -> watch (state push, any subset of keys):

| key     | type   | meaning                                  |
|---------|--------|------------------------------------------|
| TITLE   | string | track title                              |
| ARTIST  | string | artist                                   |
| SOURCE  | string | name of the selected media app           |
| PLAYING | uint8  | 1 playing, 0 paused/stopped              |
| VOLUME  | uint8  | music volume, percent 0-100              |
| POSITION | int32 | playback position, seconds (watch ticks it locally while PLAYING) |
| DURATION | int32 | track length, seconds (0 = unknown)      |

Watch -> phone:

| key     | type  | value                                                      |
|---------|-------|------------------------------------------------------------|
| COMMAND | uint8 | 0 refresh, 1 play/pause, 2 next, 3 prev, 4 vol+, 5 vol-, 6 next source |

Buttons: Up = next, Select = play/pause, Down = previous;
long Up/Down = volume up/down; long Select = switch source.
