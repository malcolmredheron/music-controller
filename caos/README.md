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

## Garmin

The Connect IQ app in `garmin/` builds with the rules in
[softmax-universe/caos-garmin](https://github.com/softmax-universe/caos-garmin),
mounted by the root `.caos-expr` at `caos-garmin/` (its `rules/`) from one
pinned commit, as caos-android's are. The SDK (Connect IQ 9.3.1) comes with
that commit.

Both Garmin directories are tools, not jobs, because they hold keys:
`monkeyc` signs with your developer key as it compiles, Garmin serves
device files only to a signed-in account, and the upload signs in to the
store. Run them; `eval-path` only forms them.

| tool | what it does |
|---|---|
| `garmin-app` | caos-garmin's `rules/app` on `garmin/`: with `device=fr965`, `music.prg` to sideload; with no arguments, `music.iq`. Also `build.log`, `timings.txt` |
| `garmin-beta` | caos-garmin's `rules/store` on `garmin/`, under the beta's app id: builds `music-beta.iq` and uploads it as the next version of the Connect IQ store beta (`scripts/garmin-build`'s `BETA_ID` and `BETA_STORE_ID`). Returns it with `upload.txt`, the version uploaded |

### Getting a change onto the watch

Edit `garmin/` in a caos session, then:

    run sources/music-controller/<layer>/caos/garmin-beta

The Connect IQ phone app installs the new version on the watch when it
next syncs (usually quickly, sometimes hours), as with
`garmin-build beta --upload`. caos caches a run on its inputs, so running it
again on the same `garmin/` does not upload again; any change to `garmin/`
uploads the next version. For a `.prg` to sideload instead:

    run sources/music-controller/<layer>/caos/garmin-app {device: fr965}

and fetch it with caos' `sendme-export`.

### The secret

One caos secret holds everything, as `key=value` lines (caos-garmin's
README, "Secrets", lists every field). For this app:

```bash
{
  echo "developer-key-base64=$(base64 -w0 ~/.Garmin/developer_key.der)"
  # Device files: your Garmin account, if it has no two-step sign-in ...
  echo "garmin-username=<you@example.com>"
  echo "garmin-password=<password>"
  # ... or else the SDK manager's token, after connect-iq-sdk-manager login here:
  # echo "sdk-manager-token-base64=$(base64 -w0 ~/.Garmin/ConnectIQ/token.json)"
  # The store: the account above, or else the request scripts/ciq-upload reads
  # (lasts about two weeks, as there):
  # echo "store-curl-base64=$(base64 -w0 < .ciq-upload/curl.txt)"
} > <keys-dir>/garmin-music-controller.txt
chmod 600 <keys-dir>/garmin-music-controller.txt
```

The developer key must be the one every earlier upload was signed with.
Grant the secret to the two tool directories:

```text
# <secrets-dir>/garmin-music-controller
value:@=../<keys-dir>/garmin-music-controller.txt
# The newest 20 commits of master (push again after it moves):
reader:@@=git+https://github.com/malcolmredheron/music-controller?ref=refs/heads/master&dir=caos/garmin-beta
reader:@@=git+https://github.com/malcolmredheron/music-controller?ref=refs/heads/master&dir=caos/garmin-app
# Or whatever is in one caos session, as an agent edits it:
reader:@=sources/music-controller/<layer>/caos/garmin-beta session=<session id>
reader:@=sources/music-controller/<layer>/caos/garmin-app session=<session id>
```

then `caos-cli secrets-push --dir=<secrets-dir> --server=<server>`. A
session reader covers every edit an agent makes in that session, so it is
the one to add for "change the app in caos and get it on the watch"; it
needs a push per session. Without a grant that covers the version you run,
the tools fail with "no developer key", "no device files" or "no store
sign-in". Moving `caos/` to another caos-garmin commit changes the curry
directories, so a branch grant needs a push for the commits that do it.

The local route (`nix develop .#garmin`, `garmin-build`) is unchanged and
does the same; `garmin/README.md` describes it. The simulator stays local.
