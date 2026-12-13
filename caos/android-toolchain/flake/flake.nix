{
  description = "caos worker image for the Android build: JDK 17 + the Android SDK, no emulator";

  # Same input as the repo's root flake, and built against the repo's root
  # flake.lock (bound as --lock by ../.caos-expr), so this image and
  # `nix develop` use the same SDK. nix prunes the lock's extra inputs.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        config = {
          allowUnfree = true;
          android_sdk.accept_license = true;
        };
      };

      # Keep in step with the root flake.nix and android/*/build.gradle.kts.
      apiLevel = "35";
      buildTools = "35.0.0";

      # Only what `assembleDebug` reads: no emulator, system images or NDK,
      # which are most of the size of the dev shell's SDK.
      androidComposition = pkgs.androidenv.composeAndroidPackages {
        platformVersions = [ apiLevel ];
        buildToolsVersions = [ buildTools ];
        includeEmulator = false;
        includeSystemImages = false;
        includeNDK = false;
        cmdLineToolsVersion = "13.0";
      };
      sdkRoot = "${androidComposition.androidsdk}/libexec/android-sdk";

      # /worker: a script interpreter, like caos' std/bash. Each job binds its
      # own script as `worker1`.
      workerRoot = pkgs.runCommand "android-toolchain-worker" { } ''
        mkdir -p $out
        install -m 755 ${./worker} $out/worker
      '';
    in
    {
      packages.${system}.caosImage = pkgs.dockerTools.buildLayeredImage {
        name = "music-controller-android-toolchain";
        tag = "latest";
        contents = [
          workerRoot
          pkgs.bashInteractive
          pkgs.coreutils
          pkgs.findutils
          pkgs.gnugrep
          pkgs.gnused
          pkgs.gawk
          pkgs.gnutar
          pkgs.gzip
          pkgs.unzip
          pkgs.which
          pkgs.cacert
          pkgs.jdk17
        ];
        config.Env = [
          "PATH=/bin"
          "JAVA_HOME=${pkgs.jdk17.home}"
          "ANDROID_HOME=${sdkRoot}"
          "ANDROID_SDK_ROOT=${sdkRoot}"
          # The aapt2 Gradle downloads from Maven is a generic Linux binary that
          # cannot run here (no /lib64 loader); the jobs point AGP at this one.
          "AAPT2=${sdkRoot}/build-tools/${buildTools}/aapt2"
          "SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
        ];
      };
    };
}
