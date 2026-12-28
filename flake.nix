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

        # Garmin Connect IQ: the SDK + device files are one pinned tree (see garmin/README.md);
        # its simulator is a prebuilt GTK/WebKit binary, run through nix-ld with these libs.
        garminLibs = pkgs.lib.makeLibraryPath (with pkgs; [
          atk cairo expat fontconfig freetype gtk3 gdk-pixbuf glib webkitgtk_4_1 libjpeg8
          pango libpng libsecret libsm libsoup_3 stdenv.cc.cc.lib systemd libusb1
          libx11 libxext libxkbcommon libxxf86vm zlib libGL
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

        devShells.garmin = pkgs.mkShellNoCC {
          packages = [ pkgs.jdk17 pkgs.xvfb pkgs.openbox pkgs.xdotool pkgs.imagemagick ];
          LD_LIBRARY_PATH = garminLibs;
          shellHook = ''
            export CIQ_HOME="''${CIQ_HOME:-$HOME/.Garmin/ConnectIQ}"
            sdk=$(ls -d "$CIQ_HOME"/Sdks/connectiq-sdk-lin-* 2>/dev/null | sort | tail -1)
            if [ -n "$sdk" ]; then export PATH="$sdk/bin:$PATH"; else echo "no Connect IQ SDK in $CIQ_HOME/Sdks"; fi
            export PATH="$PWD/scripts:$PATH"
          '';
        };

        devShells.pebble =pkgs.mkShellNoCC { # no CC: waf must use the SDK arm toolchain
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
