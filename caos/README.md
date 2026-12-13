# Building in caos

The Android build as caos jobs. Each job is a directory with a `.caos-expr`;
caos runs a job when its path is evaluated and caches the result on the job's
inputs, so a job re-runs only when something it reads changes.

| job | reads | produces | re-runs when |
|---|---|---|---|
| `android-toolchain` | `android-toolchain/flake/`, `flake.lock` | worker image: JDK 17, SDK 35, build-tools 35.0.0 | the nixpkgs pin or the flake changes |
| `android-gradle-deps` | the toolchain; Gradle files and manifests only | `gradle-home/`: the wrapper, the downloaded libraries, the compiled build scripts, the dexed libraries and Gradle's build cache | a dependency, plugin, Gradle or manifest changes |
| `android-app` | the toolchain, the deps; `android/app`, the root Gradle files, testplayer's build script | `app-debug.apk`, `build.log` | app code changes |
| `android-testplayer` | the same, the other way round | `testplayer-debug.apk`, `build.log` | testplayer code changes |

The assemble jobs build with `--offline`, so the only job that downloads is
`android-gradle-deps`, and editing Kotlin never re-runs it.

The deps job also does all the work that depends only on the build scripts and
the libraries (by building a placeholder app) and keeps Gradle's caches of it,
so an app build compiles only your code: about 18 s of Gradle plus about 17 s
to fetch the 1.5 GB cache, against 86 s of Gradle before. Each APK job writes
`timings.txt` with the seconds per phase. Gradle reuses those caches only if
both jobs build at the same paths with the same flags; keep `deps.sh` and
`android-assemble.sh` in step.

## Running

From a caos session with this repo at `sources/music-controller/<layer>`:

    eval-path sources/music-controller/<layer>/caos/android-app

returns the hash of a tree holding `app-debug.apk`, `build.log` and `timings.txt`; read them
with caos' `ls`/`read` and `root=<hash>`. Same for `caos/android-testplayer`.

## How it fits together

- The root `.caos-expr` pins caos (one commit, written twice on one line each),
  mounts its `flake-builder` and `deep-deps` at `caos-core/` in the evaluated
  tree, and runs deep-deps. That lets a job name files elsewhere in the repo in
  its `DEPS` (`<path> <name>`), mounted at `DEEP-DEPS/<name>`.
- Each job assembles its own project tree with `graft` from exactly the files it
  needs, so its cache key is those files and nothing else.
- The toolchain image's `/worker` runs the script bound as `worker1`, the way
  caos' `std/bash` does; a job's script writes its result with
  `caos put <dir> /cas/out`.
- `versionName` comes from `-PversionStamp`, which the assemble job sets to a
  hash of its input tree, since there is no git checkout in a job.

The Android emulator (`scripts/emu-*`) needs `/dev/kvm` and stays local.
