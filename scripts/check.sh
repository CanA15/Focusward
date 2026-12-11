#!/bin/zsh
set -euo pipefail

readonly repo_root="${0:A:h:h}"
work_dir=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/focusward-check.XXXXXX")
readonly work_dir
trap '/bin/rm -rf "$work_dir"' EXIT
readonly derived_data="$work_dir/DerivedData"
readonly build_log="$work_dir/xcodebuild.log"

developer_dir="${DEVELOPER_DIR:-}"
if [[ -z "$developer_dir" ]]; then
  developer_dir=$(/usr/bin/xcode-select -p 2>/dev/null || true)
fi
if [[ ! -x "$developer_dir/usr/bin/xcodebuild" && -x "/Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild" ]]; then
  developer_dir="/Applications/Xcode.app/Contents/Developer"
fi
export DEVELOPER_DIR="$developer_dir"

cd "$repo_root"

print "Checking Swift formatting and syntax rules…"
/usr/bin/xcrun swift format lint --configuration "$repo_root/.swift-format" --strict --recursive Focusward FocuswardTests

if command -v swiftlint >/dev/null 2>&1; then
  print "Running SwiftLint (strict)…"
  swiftlint lint --strict
else
  print "SwiftLint not installed locally (enforced strictly in GitHub Actions)."
fi

print "Checking shell scripts…"
/bin/zsh -n "$repo_root"/install.sh "$repo_root"/scripts/*.sh

print "Building and running tests (warnings as errors)…"
"$developer_dir/usr/bin/xcodebuild" \
  -project "$repo_root/Focusward.xcodeproj" \
  -scheme Focusward \
  -derivedDataPath "$derived_data" \
  -destination "platform=macOS" \
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES \
  clean test | /usr/bin/tee "$build_log"

if command -v swiftlint >/dev/null 2>&1; then
  print "Running SwiftLint analyzer (unused imports & declarations)…"
  swiftlint analyze --strict --compiler-log-path "$build_log"
fi
