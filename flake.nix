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
      in {
        devShells.default = pkgs.mkShell {
          packages = [
            androidSdk
            pkgs.jdk17
            pkgs.gradle
            pkgs.android-tools # adb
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
      });
}
