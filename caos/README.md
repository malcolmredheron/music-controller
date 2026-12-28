# Building in caos

The Android build as caos jobs, using the generic rules in
[softmax-universe/caos-android](https://github.com/softmax-universe/caos-android),
the Pebble build, using those in
[softmax-universe/caos-pebble](https://github.com/softmax-universe/caos-pebble)
(see Pebble, below), and the Garmin build and store upload, using those in
[softmax-universe/caos-garmin](https://github.com/softmax-universe/caos-garmin)
(see Garmin, below).
Each job is a directory with a `.caos-expr`; caos runs a job when its path is
evaluated and caches the result on the job's inputs, so a job re-runs only
when something it reads changes.

| job | what it is | re-runs when |
|---|---|---|
| `android-gradle-deps` | `rules/gradle-files` on `android/`, then `rules/gradle-deps`: a Gradle home with everything the build downloads, and the work that depends only on that | a Gradle file or a manifest changes (a code edit re-runs the short gradle-files step, whose output does not change) |
| `android-app` | the APK to install. A tool, the directory you grant the signing key to: caos-android's `rules/sign` curried with `android-app-unsigned`'s APK; returns `app-debug.apk` signed with the app's own key (see Signing) and `signing.txt` | `android-app-unsigned` changes |
| `android-app-unsigned` | `rules/apk`, module `app`: `app-debug.apk` signed with a throwaway debug key, `build.log`, `timings.txt`; the input to `android-app` | anything in `android/` changes |
| `android-testplayer` | `rules/apk`, module `testplayer`: `testplayer-debug.apk`, `build.log`, `timings.txt` | anything in `android/` changes |

The APK jobs build `--offline`; only the dependency job downloads.
`versionName` gets the hash caos-android's rules pass as `-PcaosInputHash`,
since a job has no git checkout.

The rules come from one pinned commit of caos-android's main, mounted once
by the root `.caos-expr` at `caos-android/` (its `rules/`, in the evaluated
tree only). Each job names the rules it uses in its `DEPS` file, such as
`../../caos-android/apk apk`. To move to a newer caos-android, change the
one `rev=` in the root `.caos-expr`.

## Running

From a caos session with this repo at `sources/music-controller/<layer>`:

    run sources/music-controller/<layer>/caos/android-app

returns `app-debug.apk` signed with the app's own key, and `signing.txt`
(see Signing). It is a tool, not a job: `eval-path` only forms it. To get
the APK onto a phone, send it with caos' `sendme-export` and receive it with
`sendme receive <ticket>`.

    eval-path sources/music-controller/<layer>/caos/android-app-unsigned

returns the hash of the build itself: `app-debug.apk` with a throwaway key,
`build.log` and `timings.txt`; read them with caos' `ls`/`read` and
`root=<hash>`. Same for `caos/android-testplayer`.

## Signing

`rules/apk` signs with a fresh debug key each time, so
`android-app-unsigned` does not install over an earlier install.
`android-app` re-signs it with the app's own key. It is a curry of
caos-android's `rules/sign` with `apk` bound to `android-app-unsigned`'s
output, and it is what you GRANT the key to: its evaluated tree holds the
`android/` source, so a grant approves exactly the versions you name.
Building and signing stay separate so that the key reaches only
`rules/sign`, never Gradle or the project's code. Run it as a tool, with no
arguments:

    run sources/music-controller/<layer>/caos/android-app

The key is a caos secret in your store, bound to
`com.example.musiccontroller`; nothing in this repo holds it. For the debug
key your local builds already use, the keystore is
`.android-home/debug.keystore` (the dev shell's `ANDROID_USER_HOME`), so a
signed caos build installs over a local one. caos-android's README,
"Signing", says how to write the key file. The secret's readers say which
versions may sign:

```text
# <secrets-dir>/android-key-music-controller
value:@=<path to the key file, relative to this one>
# The newest 20 commits of a branch (push again after it moves):
reader:@@=git+https://github.com/malcolmredheron/music-controller?ref=refs/heads/master&dir=caos/android-app
# Or whatever is in one caos session, as an agent edits it:
reader:@=sources/music-controller/<layer>/caos/android-app session=<session id>
```

Without a grant that covers the version you run, it fails with "no key".
Moving `caos/` to another caos-android commit changes the curry directory,
so a branch grant needs a push for the commits that do it.

The Android emulator (`scripts/emu-*`) needs `/dev/kvm` and stays local.

## Pebble

The watch app in `watch/` builds with the rules in
[softmax-universe/caos-pebble](https://github.com/softmax-universe/caos-pebble),
mounted by the root `.caos-expr` at `caos-pebble/` (its `rules/`) from one
pinned commit, as caos-android's are. The SDK comes with that commit, so
moving to a newer SDK is moving the one `rev=`.

| job | what it is | re-runs when |
|---|---|---|
| `pebble-app` | `rules/app` on `watch/`: `music-controller.pbw` (every platform in `watch/package.json`), `build.log`, `timings.txt` | anything in `watch/` changes |

    eval-path sources/music-controller/<layer>/caos/pebble-app

returns the hash of a tree holding the `.pbw`. To get it onto a watch, send
it with caos' `sendme-export`, receive it on a computer with
`sendme receive <ticket>`, and install it with `pebble install`. The Pebble
emulator (`pebble install --emulator`) stays local.
