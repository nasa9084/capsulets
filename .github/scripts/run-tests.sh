#!/bin/bash
# Run the tests on an iPhone simulator. Arguments are suite names (one or more):
#   unit          logic tests (AppUnitTests)
#   smoke         the few UI tests that run on every PR (AppSmokeUITests)
#   app-ui        all UI tests for the app's screens
#   ui            same as app-ui
#   standalone-ui launch check for CapsuletsLite. Built with a separate scheme, StandaloneTests
#   all           unit, app-ui and standalone-ui
# Build once up front (build-for-testing), then run the chosen suites together with test-without-building
set -euo pipefail

suites=()
for name in "$@"; do
  case "$name" in
    ui) suites+=(app-ui) ;;
    all) suites+=(unit app-ui standalone-ui) ;;
    unit | smoke | app-ui | standalone-ui) suites+=("$name") ;;
    *) echo "知らないスイート: $name" >&2; exit 2 ;;
  esac
done
[ ${#suites[@]} -gt 0 ] || { echo "スイートを指定してください" >&2; exit 2; }

only_testing() {
  case "$1" in
    unit) echo "-only-testing:AppUnitTests" ;;
    smoke) echo "-only-testing:AppUITests/AppSmokeUITests" ;;
    app-ui) echo "-only-testing:AppUITests" ;;
    standalone-ui) echo "-only-testing:CapsuletsLiteUITests" ;;
    class:*) echo "-only-testing:${1#class:}" ;;
  esac
}

summary() {
  echo "$1"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then echo "$1" >> "$GITHUB_STEP_SUMMARY"; fi
}

# Use the first iPhone of the newest installed iOS
UDID=$(xcrun simctl list devices available -j | jq -r '
  [.devices | to_entries[] | select(.key | contains("iOS")) ]
  | sort_by(.key | capture("iOS-(?<a>[0-9]+)-(?<b>[0-9]+)") | [(.a | tonumber), (.b | tonumber)])
  | last | .value | map(select(.name | startswith("iPhone"))) | first | .udid')
xcrun simctl list devices available | grep "$UDID"
xcrun simctl list runtimes

# Omit xcodebuild's verbose output (compile commands and so on)
quiet() {
  grep --line-buffered -vE "^\s*(Compile|SwiftCompile|SwiftDriver|Ld |CodeSign|ProcessInfoPlist|Copy|CpResource|builtin-|cd |export |/Applications/Xcode|SwiftEmitModule|SwiftMergeGeneratedHeaders|ExtractAppIntentsMetadata|write-file|mkdir|Touch|RegisterExecutionPolicyException|Validate|GenerateAssetSymbols|ScanDependencies|ClangStatCache|SwiftExplicitDependency|ProcessProductPackaging|EmitSwiftModule|CreateBuildDirectory|GenerateDSYMFile|Linking|Signing)" || true
}

destination=(-project Capsulets.xcodeproj -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath build/DerivedData)
common=(-scheme Tests "${destination[@]}")
standalone=(-scheme StandaloneTests "${destination[@]}")
wants_standalone=false
for suite in "${suites[@]}"; do
  if [ "$suite" = standalone-ui ]; then wants_standalone=true; fi
done

mkdir -p build
summary "### 所要時間（スイート: ${suites[*]}）"
t=$SECONDS
xcodebuild build-for-testing "${common[@]}" -resultBundlePath build/build.xcresult 2>&1 | quiet
summary "- ビルド: $((SECONDS - t)) 秒"
if [ "$wants_standalone" = true ]; then
  # Same derivedDataPath, so shared build products are reused from the build above
  t=$SECONDS
  xcodebuild build-for-testing "${standalone[@]}" -resultBundlePath build/build-standalone.xcresult 2>&1 | quiet
  summary "- CapsuletsLite のビルド: $((SECONDS - t)) 秒"
fi

# Boot the simulator after the build finishes. The first boot uses up the machine for a few minutes,
# and booting during the build stretched it from 2 to 18 minutes (the total wait is the same either way)
t=$SECONDS
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b >/dev/null
summary "- シミュレータの起動: $((SECONDS - t)) 秒"
# Run unit tests and UI tests in separate xcodebuild invocations. Running them back to back in one go sometimes failed the first launch:
# the UI test tried to launch the same app while the test app that hosted the unit tests had not fully exited yet
run_group() {
  local name="$1"
  shift
  local only=()
  for suite in "$@"; do
    # shellcheck disable=SC2207
    only+=($(only_testing "$suite"))
  done
  local t=$SECONDS
  local result=0
  local retry=()
  # The simulator occasionally fails to launch the app in UI tests (does not have a process ID),
  # so rerun only the failed tests once. A real failure fails both times, so it is not missed
  if [ "${name#ui-}" != "$name" ]; then retry=(-retry-tests-on-failure -test-iterations 2); fi
  local scheme=("${common[@]}")
  if [ "$name" = ui-standalone-ui ]; then scheme=("${standalone[@]}"); fi
  xcodebuild test-without-building "${scheme[@]}" "${only[@]}" ${retry[@]+"${retry[@]}"} \
    -parallel-testing-enabled NO \
    -test-timeouts-enabled YES -default-test-execution-time-allowance 180 \
    -resultBundlePath "build/$name.xcresult" 2>&1 | quiet | tee "build/$name.log" || result=$?
  if [ "$result" -eq 0 ]; then
    summary "- ${name}（$*）: 成功、$((SECONDS - t)) 秒 （アプリの準備を含む）"
  else
    summary "- ${name}（$*）: **失敗**、$((SECONDS - t)) 秒 （アプリの準備を含む）"
  fi
  # Per-bundle test counts and times (the time the tests themselves took).
  # They can be mixed into the same line as app logs, so also search from the middle of a line
  grep -oE "Test Suite '[A-Za-z]+\.xctest' (passed|failed)|Executed [0-9]+ tests?, with [^)]*\) in [0-9.]+ \([0-9.]+\) seconds" \
    "build/$name.log" \
    | awk -F"'" '/^Test Suite/ { bundle = $2; next } bundle != "" { print "  - " bundle ": " $0; bundle = "" }' \
    | while read -r line; do summary "  $line"; done
  return "$result"
}

unit=()
ui=()
for suite in "${suites[@]}"; do
  if [ "$suite" = unit ]; then unit+=("$suite"); else ui+=("$suite"); fi
done
status=0
if [ ${#unit[@]} -gt 0 ]; then run_group unit-tests "${unit[@]}" || status=1; fi
# Run each UI test suite in its own xcodebuild (so a simulator problem in one suite does not carry over to the next)
for suite in ${ui[@]+"${ui[@]}"}; do
  # Terminate the app from the previous suite
  xcrun simctl terminate "$UDID" com.nasa9084.capsulets.AppTestHost >/dev/null 2>&1 || true
  case "$suite" in
    app-ui)
      # Run each test class in its own xcodebuild. If the simulator hangs and a test times out,
      # xcodebuild ends without running the rest of that run (and does not retry), so keep the scope small.
      # Rerun only the failed classes once. A real failure fails both times
      target=AppUITests
      for class in $(grep -hoE "^final class [A-Za-z]+UITests" "Tests/$target"/*.swift | awk '{print $3}' | sort); do
        if ! run_group "ui-$class" "class:$target/$class"; then
          summary "  - $class をもう 1 回動かす"
          xcrun simctl terminate "$UDID" com.nasa9084.capsulets.AppTestHost >/dev/null 2>&1 || true
          run_group "ui-$class-again" "class:$target/$class" || status=1
        fi
      done
      ;;
    *) run_group "ui-$suite" "$suite" || status=1 ;;
  esac
done
exit $status
