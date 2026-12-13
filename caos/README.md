# Building in caos

The Android build as caos jobs, using the generic rules in
[softmax-universe/caos-android](https://github.com/softmax-universe/caos-android).
Each job is a directory with a `.caos-expr`; caos runs a job when its path is
evaluated and caches the result on the job's inputs, so a job re-runs only
when something it reads changes.

| job | what it is | re-runs when |
|---|---|---|
| `android-gradle-deps` | `rules/gradle-files` on `android/`, then `rules/gradle-deps`: a Gradle home with everything the build downloads, and the work that depends only on that | a Gradle file or a manifest changes (a code edit re-runs the short gradle-files step, whose output does not change) |
| `android-app` | `rules/apk`, module `app`: `app-debug.apk`, `build.log`, `timings.txt` | anything in `android/` changes |
| `android-app-signed` | caos-android's `rules/sign` on `android-app`'s APK: `app-debug.apk` signed with the app's own key (see Signing), `signing.txt` | `android-app` changes |
| `android-testplayer` | `rules/apk`, module `testplayer`: `testplayer-debug.apk`, `build.log`, `timings.txt` | anything in `android/` changes |

The APK jobs build `--offline`; only the dependency job downloads.
`versionName` gets the hash caos-android's rules pass as `-PcaosInputHash`,
since a job has no git checkout.

The rules are pinned to one caos-android commit, written once per job (a
`.caos-expr` line cannot be wrapped or spliced): change every `rev=` under
`caos/` together.

## Running

From a caos session with this repo at `sources/music-controller/<layer>`:

    eval-path sources/music-controller/<layer>/caos/android-app

returns the hash of a tree holding `app-debug.apk`, `build.log` and
`timings.txt`; read them with caos' `ls`/`read` and `root=<hash>`. Same for
`caos/android-testplayer`. To get an APK onto a phone, send it with caos'
`sendme-export` and receive it with `sendme receive <ticket>`.

## Signing

`android-app` is signed with a fresh debug key each time, so it does not
install over an earlier install. `android-app-signed` re-signs it with the
app's own key, using caos-android's `rules/sign`. The key is a caos secret in
your store, bound to `com.example.musiccontroller` and granted to that rule
only; nothing in this repo holds it. caos-android's README, "Signing", says
how to write and grant it. For the debug key your local builds already use,
the keystore is `.android-home/debug.keystore` (the dev shell's
`ANDROID_USER_HOME`), so a signed caos build installs over a local one.

Without the grant, `android-app-signed` fails with "no key" (no key granted
at all) or "no key is bound to com.example.musiccontroller" (keys for other
apps only). After moving `caos/` to a caos-android commit
where `rules/sign`, its image or its caos pin changed, push the grant again.

The Android emulator (`scripts/emu-*`) needs `/dev/kvm` and stays local.
