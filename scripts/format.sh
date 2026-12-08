#!/bin/zsh
set -euo pipefail

readonly repo_root="${0:A:h:h}"

developer_dir="${DEVELOPER_DIR:-}"
if [[ -z "$developer_dir" ]]; then
  developer_dir=$(/usr/bin/xcode-select -p 2>/dev/null || true)
fi
if [[ ! -x "$developer_dir/usr/bin/xcodebuild" && -x "/Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild" ]]; then
  developer_dir="/Applications/Xcode.app/Contents/Developer"
fi
export DEVELOPER_DIR="$developer_dir"

cd "$repo_root"
/usr/bin/xcrun swift format format --configuration "$repo_root/.swift-format" --in-place --recursive Focusward FocuswardTests
/usr/bin/xcrun swift format lint --configuration "$repo_root/.swift-format" --strict --recursive Focusward FocuswardTests
print "Formatted and verified Swift sources."
