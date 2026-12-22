#!/bin/bash
# What a pull request or push to main changed, as ci.yml's job outputs, so that only the checks it can affect run (a
# manual run, or a diff that cannot be read, runs all):
# - code: anything but docs and text files (Markdown, .txt, docs/, licence and notice files, .claude/). Without it no
#   job runs but `linux-smoke`, which still holds the privacy check.
# - startup: anything a packaged Mac launch is built from or reads (not the test app, the Linux image, Linux-only
#   natives, CI's own check scripts or Python tools: the gate launches the anchor's test app). Else no Mac runner.
# - arm64: on pull requests, what can differ on arm64 Linux (natives, the image, the Gradle build, the Linux build
#   action, the native fixtures) and the scripts its jobs run; on main, every code change runs arm64.
# - loader: on pull requests, what the Mac's ELF loader and bionic shim are made of and tested with (native/, the
#   Java beside them, the fixture libraries and their tests); on main, every code change runs `mac-native`.
# - affected: on pull requests, what scripts/affected-check.py exercises: the selection scripts, the runtime's class and
#   resource recorders (the probes the translator puts in, the resources the asset manager reports), and the test app's files and build it changes and reads; on main, every code change runs it.
# - cpu: on pull requests, what most of a test run's CPU goes to (the DEX translator, class loading and its caches, the
#   framework jar, the Robolectric copies, the test runner, the image's recipe) and the gate itself: `test-cpu-gate`, which is
#   advisory, runs for those; on main, every code change runs it.
# - app: whether the test app's own sources changed (what `changed-lines` reports on).
#   scripts/ci-changes.sh EVENT REF BASE HEAD   (writes to $GITHUB_OUTPUT)
#   scripts/ci-changes.sh --files < LIST        (prints them for a pull request that changed the files on stdin)
set -euo pipefail
code=true startup=true arm64=true loader=true affected=true cpu=true app=true
files="" pr=""
if [[ "$1" == --files ]]; then
  files="$(cat)" pr=1
else
  EVENT="$1" REF="$2" BASE="$3" HEAD_SHA="$4"
  if [[ "$EVENT" == pull_request ]]; then
    pr=1
    files="$(git diff --no-renames --name-only "$BASE...$HEAD_SHA")"
  elif [[ "$EVENT" == push && "$REF" == refs/heads/main && -n "$BASE" ]] && git cat-file -e "$BASE^{commit}" 2>/dev/null; then
    files="$(git diff --no-renames --name-only "$BASE..$HEAD_SHA")"
  fi
fi
docs='(\.md|\.txt)$|^docs/|^\.claude/|^website/|^scripts/docs-site\.py$|^\.github/workflows/docs\.yml$|^(LICENSE|NOTICE)(\.md|\.txt)?$'
linux_only='^(testapks/|docker/|native/linux/|packaging/|\.github/actions/|\.github/workflows/(release|corpus|retry-hosted-runner|throughput|visual-diff)\.yml$|scripts/hooks/|scripts/jdi/)|^scripts/[^/]+\.(py|java|json)$|^scripts/(ci-[a-z-]+|docker-build|check-[a-z0-9-]+|[a-z0-9-]+-check)\.sh$'
arm='^(native/|docker/|build\.gradle\.kts$|settings\.gradle|gradle/|\.github/actions/linux-build/|testapks/(loader|bitmap|media|fd)-fixture/|scripts/((docker-build|ci-(smoke|lanes|load-image|builder|class-apks))\.sh|ci-fetch-artifact\.py)$)'
loader_re='^(apksim$|native/[^/]+$|scripts/((build-native|prepare-runtime|setup|native-loader-check|native-overflow-check)\.sh|(instrument|canvas-check|ctl|native-census|native-stubs-check|so-imports)\.py)$|runtime/src/main/java/dev/apksim/(AppLoader|Descriptors|DexLoading|ElfLoader|FastNativeLoader|JniNames|LocalSockets|Native[A-Za-z]*|ReplacedClasses|ShadowSimProcess|SystemLoader|DevicePaths|Crashes|SimWindow|Restarts|Main)\.java$|testapks/(loader|bitmap|fd)-fixture/|testapks/composeapp/plugin/src/main/jniLibs/|testapks/composeapp/app/src/main/(jniLibs/|assets/loader-fixture/|kotlin/.*/(Loader|OnLoad|Page|Bitmap|Fd)Fixtures?\.kt$)|testapks/composeapp/app/src/androidTest/kotlin/.*/(Native[A-Za-z]*|DexLoading|DescriptorOwnership|ProcFiles)Test\.kt$|\.github/workflows/ci\.yml$)'
affected_re='^(scripts/(affected[a-z-]*|instrument|suitetimes)\.py$|runtime/src/main/java/(dev/apksim/(Instrument|ResourceHits|ClassCache|dex/(Probes|Coverage|ClassTranslator))|org/robolectric/res/android/CppAssetManager2)\.java$|testapks/composeapp/(gradlew$|[^/]+\.(kts|properties)$|gradle/|app/[^/]+\.(kts|pro)$|app/src/main/kotlin/dev/apksim/composeapp/(NullBindingService|MainActivity)\.kt$|app/src/androidTest/java/dev/apksim/composeapp/SyncCache\.java$|app/src/androidTest/kotlin/.*/IgnoredTest\.kt$)|\.github/workflows/ci\.yml$)'
cpu_re='^(docker/Dockerfile$|build\.gradle\.kts$|scripts/(test-cpu-gate[^/]*|train\.sh|instrument\.py)$|runtime/src/main/java/(org/robolectric/|dev/apksim/(dex/|(AppClasses|ApkCache|ClassCache|DexLoading|FrameworkFlattener|Instrument)\.java$)))'
if [[ -n "$files" ]]; then
  has() { grep -qE "$1" <<<"$files"; }
  grep -qvE "$docs" <<<"$files" || code=false
  mac="$(grep -vE "$docs" <<<"$files" | grep -vE "$linux_only" || true)"
  [[ -n "$mac" ]] || has '^scripts/(startup|footprint)-gate' || startup=false
  has '^testapks/composeapp/app/src/main/' || app=false
  if [[ -n "$pr" ]]; then
    has "$arm" || arm64=false
    has "$loader_re" || loader=false
    has "$affected_re" || affected=false
    has "$cpu_re" || cpu=false
  fi
fi
for o in code startup arm64 loader affected cpu app; do echo "$o=${!o}"; done | tee -a "${GITHUB_OUTPUT:-/dev/null}"
