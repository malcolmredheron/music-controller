# Jobs 3a/3b: build one module's debug APK, offline, against job 2's cache.
#
# Args:
#   project      the android/ tree, with the OTHER module cut down to its build
#                script (see each job's .caos-expr)
#   gradle-deps  job 2's output: gradle-home/ (wrapper, module cache, and the
#                compiled scripts, dexed libraries and build cache)
#   module       app or testplayer
# Output: <module>-debug.apk, build.log, and timings.txt (seconds per phase).
set -euo pipefail

timings=/tmp/timings.txt
last=$SECONDS
mark() { printf '%-24s %4ds\n' "$1" $((SECONDS - last)) >> "$timings"; last=$SECONDS; }

export HOME=/tmp/home
export GRADLE_USER_HOME=/tmp/gradle-home
export ANDROID_USER_HOME=/tmp/android-user
mkdir -p "$HOME" "$ANDROID_USER_HOME"

caos get /cas/args/module
module=$(cat /cas/args/module)

# Gradle writes into its user home (locks, file hashes), so build on a copy.
caos get -r /cas/args/gradle-deps
mark 'fetch gradle-home'
cp -rL /cas/args/gradle-deps/gradle-home "$GRADLE_USER_HOME"
chmod -R u+w "$GRADLE_USER_HOME"
mark 'copy gradle-home'

caos get -r /cas/args/project
mkdir -p /tmp/project
cp -rL /cas/args/project/. /tmp/project/
chmod -R u+w /tmp/project
cd /tmp/project
mark 'fetch+copy project'

# The build has no git checkout to describe, so stamp versionName with the
# content hash of its input instead: the same sources always give the same APK,
# and `dumpsys package` still says exactly which build is installed.
stamp="caos-$(caos hash /cas/args/project | cut -c1-12)"

log=/tmp/build.log
# --build-cache, the paths and the -P flags match deps.sh, so the work it did
# for the same build scripts and libraries is reused here.
if ! bash ./gradlew --offline --no-daemon --console=plain --stacktrace --build-cache \
    -Pandroid.aapt2FromMavenOverride="$AAPT2" \
    -Pkotlin.compiler.execution.strategy=in-process \
    -PversionStamp="$stamp" \
    ":$module:assembleDebug" >"$log" 2>&1; then
  echo "android-assemble: :$module:assembleDebug failed; last 200 lines of its log:" >&2
  tail -n 200 "$log" >&2
  exit 1
fi
mark 'gradle'

out=/tmp/out
mkdir -p "$out"
cp "$module/build/outputs/apk/debug/$module-debug.apk" "$out/"
cp "$log" "$out/build.log"
cp "$timings" "$out/timings.txt"
caos put "$out" /cas/out
