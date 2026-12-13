# Job 2: everything Gradle needs or derives from the build scripts and the
# dependencies alone.
#
# Args: project, the android/ tree cut down to its Gradle files and manifests
# (see .caos-expr). Kotlin sources are NOT an input, so editing code never
# re-runs this job. Output: gradle-home/, a Gradle user home the assemble jobs
# copy and build --offline against.
#
# How: it builds the skeleton (one placeholder Kotlin file per module) with the
# same tasks and flags the real build uses. That downloads every plugin,
# compiler and library the real build resolves, and also does the work that
# depends only on those, which the assemble jobs then reuse instead of redoing:
#   - caches/<gradle version>/kotlin-dsl, caches/jars-*: the compiled
#     *.gradle.kts scripts and the instrumented plugin classpath;
#   - caches/transforms-*: each library extracted and dexed;
#   - caches/build-cache-1: task outputs such as the merged library dex.
# Those are only reused if the assemble jobs build at the same paths
# (/tmp/project, /tmp/gradle-home) with the same flags; keep them in step with
# ../android-assemble.sh.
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
if ! bash ./gradlew --no-daemon --console=plain --stacktrace --build-cache \
    -Pandroid.aapt2FromMavenOverride="$AAPT2" \
    -Pkotlin.compiler.execution.strategy=in-process \
    -PversionStamp=caos-deps \
    assembleDebug >"$log" 2>&1; then
  echo "gradle-deps: the skeleton build failed; last 200 lines of its log:" >&2
  tail -n 200 "$log" >&2
  exit 1
fi

# Keep the wrapper distribution (unpacked, with its .ok marker) and the caches.
# Drop the distribution zip, lock files, and what only a running daemon uses.
out=/tmp/out
mkdir -p "$out/gradle-home"
mv "$GRADLE_USER_HOME/wrapper" "$out/gradle-home/wrapper"
mv "$GRADLE_USER_HOME/caches" "$out/gradle-home/caches"
find "$out/gradle-home" \( -name '*.zip' -path '*/wrapper/dists/*' -o -name '*.lck' -o -name '*.lock' -o -name 'gc.properties' \) -type f -delete
# Gradle's records of file hashes and changes are keyed on paths and
# modification times, which copying the cache into a job changes, so they would
# only be recomputed there.
rm -rf "$out"/gradle-home/caches/journal-1 \
  "$out"/gradle-home/caches/*/fileHashes \
  "$out"/gradle-home/caches/*/fileContent \
  "$out"/gradle-home/caches/*/file-changes
du -h -d 3 "$out/gradle-home" | sort -h | tail -n 25 > "$out/gradle-home-sizes.txt" || true
cp "$log" "$out/gradle-deps.log"
caos put "$out" /cas/out
