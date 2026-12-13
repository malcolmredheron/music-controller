# Job 2: download everything Gradle needs, from the build scripts alone.
#
# Args: project, the android/ tree cut down to its Gradle files and manifests
# (see .caos-expr). Kotlin sources are NOT an input, so editing code never
# re-runs this job. Output: gradle-home/, a read-only Gradle user home holding
# the wrapper's distribution and the module cache, which the assemble jobs
# copy and build --offline against.
#
# How it gets everything: it builds the skeleton (one placeholder Kotlin file per
# module) with the same tasks the real build runs, so every plugin, compiler and
# library the real build resolves is downloaded here.
set -euo pipefail

export HOME=/tmp/home
export GRADLE_USER_HOME=/tmp/gradle-home
export ANDROID_USER_HOME=/tmp/android-user
mkdir -p "$HOME" "$GRADLE_USER_HOME" "$ANDROID_USER_HOME"

caos get -r /cas/args/project
mkdir -p /tmp/project
cp -rL /cas/args/project/. /tmp/project/
chmod -R u+w /tmp/project
cd /tmp/project

for module in app testplayer; do
  mkdir -p "$module/src/main/kotlin/caosdeps"
  printf 'package caosdeps\n\ninternal object Placeholder\n' \
    > "$module/src/main/kotlin/caosdeps/Placeholder.kt"
done

log=/tmp/gradle-deps.log
if ! bash ./gradlew --no-daemon --console=plain --stacktrace \
    -Pandroid.aapt2FromMavenOverride="$AAPT2" \
    -Pkotlin.compiler.execution.strategy=in-process \
    -PversionStamp=caos-deps \
    assembleDebug >"$log" 2>&1; then
  echo "gradle-deps: the skeleton build failed; last 200 lines of its log:" >&2
  tail -n 200 "$log" >&2
  exit 1
fi

# Keep only what a later build reads: the unpacked wrapper distribution (and its
# .ok marker) and the module cache. Drop the zip, the lock files and every
# machine-local cache (daemon logs, native libs, transforms, file hashes).
out=/tmp/out
mkdir -p "$out/gradle-home/caches"
mv "$GRADLE_USER_HOME/wrapper" "$out/gradle-home/wrapper"
mv "$GRADLE_USER_HOME/caches/modules-2" "$out/gradle-home/caches/modules-2"
find "$out/gradle-home" \( -name '*.zip' -path '*/wrapper/dists/*' -o -name '*.lck' -o -name '*.lock' -o -name 'gc.properties' \) -type f -delete
cp "$log" "$out/gradle-deps.log"
caos put "$out" /cas/out
