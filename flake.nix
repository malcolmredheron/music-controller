{
  description = "Music controller: Android app + Pebble companion";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  inputs.flake-utils.url = "github:numtide/flake-utils";

  outputs = { self, nixpkgs, flake-utils }:
    flake-utils.lib.eachSystem [ "x86_64-linux" ] (system:
      let
        pkgs = import nixpkgs {
          inherit system;
          config = {
            allowUnfree = true;
            android_sdk.accept_license = true;
          };
        };

        apiLevel = "35";
        buildTools = "35.0.0";

        androidComposition = pkgs.androidenv.composeAndroidPackages {
          platformVersions = [ apiLevel ];
          buildToolsVersions = [ buildTools ];
          includeEmulator = true;
          includeSystemImages = true;
          systemImageTypes = [ "google_apis" ];
          # x86_64 images need KVM (emulator >= 37 refuses cross-arch and non-accelerated x86_64).
          abiVersions = [ "x86_64" ];
          cmdLineToolsVersion = "13.0";
        };
        androidSdk = androidComposition.androidsdk;
        sdkRoot = "${androidSdk}/libexec/android-sdk";

        # Pebble SDK: the pebble-tool + SDK are prebuilt binaries, installed by
        # scripts/pebble-setup into ~/.local/share/pebble-sdk. The emulator (qemu-pebble)
        # needs these shared libs, found through nix-ld via LD_LIBRARY_PATH.
        pebbleLibs = pkgs.lib.makeLibraryPath (with pkgs; [
          pixman glib zlib SDL2 libpng libjpeg libslirp libX11 ncurses
          stdenv.cc.cc.lib libepoxy libxkbcommon libGL alsa-lib libpulseaudio
          libffi pcre2 libgbm openssl
        ]);
      in {
        devShells.default = pkgs.mkShell {
          packages = [
            androidSdk
            pkgs.jdk17
            pkgs.gradle
            pkgs.android-tools # adb
            pkgs.qrencode      # scripts/adb-qr-pair
          ];

          JAVA_HOME = pkgs.jdk17.home;
          ANDROID_HOME = sdkRoot;
          ANDROID_SDK_ROOT = sdkRoot;
          # Nix's aapt2 must be used; the one Gradle downloads can't run on NixOS.
          GRADLE_OPTS =
            "-Dorg.gradle.project.android.aapt2FromMavenOverride=${sdkRoot}/build-tools/${buildTools}/aapt2";

          shellHook = ''
            # Keep AVDs and emulator state inside the repo (gitignored).
            export ANDROID_USER_HOME="$PWD/.android-home"
            export ANDROID_AVD_HOME="$ANDROID_USER_HOME/avd"
            mkdir -p "$ANDROID_AVD_HOME"
            export PATH="$PWD/scripts:$PATH"
          '';
        };

        devShells.pebble = pkgs.mkShellNoCC { # no CC: waf must use the SDK arm toolchain
          packages = [ pkgs.uv pkgs.python313 pkgs.nodejs pkgs.android-tools ];
          LD_LIBRARY_PATH = pebbleLibs;
          shellHook = ''
            # waf must use the SDK arm toolchain; inherited compiler vars break it.
            unset CC CXX CPP LD AR NM RANLIB STRIP OBJCOPY OBJDUMP CFLAGS CXXFLAGS LDFLAGS CPPFLAGS
            # pebble-tool runs on the Nix python, not one uv downloads (those need nix-ld).
            export UV_PYTHON="${pkgs.python313}/bin/python3.13"
            export UV_PYTHON_DOWNLOADS=never
            # pebble-tool finds a running emulator through pb-emulator.json in the temp dir, but
            # every `nix develop` gets a fresh one: each command then boots another emulator on
            # the same flash image, which corrupts it (boot loop; fix with `pebble wipe`).
            export TMPDIR="$PWD/.pebble-home/tmp"
            export TMP="$TMPDIR" TEMP="$TMPDIR" TEMPDIR="$TMPDIR"
            mkdir -p "$TMPDIR"
            export UV_TOOL_DIR="$PWD/.pebble-home/tool"
            export UV_TOOL_BIN_DIR="$PWD/.pebble-home/bin"
            export PATH="$UV_TOOL_BIN_DIR:$PWD/scripts:$PATH"
            # -x follows the venv's python symlink, so this also catches a vanished interpreter.
            [ -x "$UV_TOOL_DIR/pebble-tool/bin/python" ] || echo "run: pebble-setup   (installs pebble-tool and the SDK)"
          '';
        };
      });
}
