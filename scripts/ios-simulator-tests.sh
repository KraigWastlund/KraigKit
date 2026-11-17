#!/bin/bash
# Builds KraigKit for an available iPhone simulator and runs every test scheme.
# GitHub Actions runs this on macos-15 after selecting Xcode 26.
# A Linux checkout cannot compile Apple platforms.

set -eu

cd "$(dirname "$0")/.."

echo "=== Toolchain ==="
xcodebuild -version
swift --version

echo "=== Simulators ==="
xcrun simctl list devices available > /tmp/kraigkit-devices.txt
awk '/iPhone/ { print; exit }' /tmp/kraigkit-devices.txt > /tmp/kraigkit-device-line.txt
line=$(cat /tmp/kraigkit-device-line.txt)
if [ -z "$line" ]; then
  echo "No available iPhone simulator." >&2
  cat /tmp/kraigkit-devices.txt >&2
  exit 1
fi

udid=$(printf '%s\n' "$line" | sed -E 's/.*\(([0-9A-Fa-f-]{36})\).*/\1/')
if [ "$udid" = "$line" ]; then
  echo "Could not parse a simulator UDID from: $line" >&2
  exit 1
fi
echo "Using simulator $udid"
echo "$line"

echo "=== Schemes ==="
xcodebuild -list > /tmp/kraigkit-xcodebuild-list.txt
cat /tmp/kraigkit-xcodebuild-list.txt

# Xcode 26 lists product schemes plus <Package>-Package, not one scheme per test target.
# The package scheme runs every test target, including the Swift 5 client target.
schemes=$(awk '
  /^[[:space:]]*Schemes:/ { in_s = 1; next }
  in_s && /^[[:space:]]*$/ { exit }
  in_s {
    gsub(/^[[:space:]]+/, "")
    gsub(/[[:space:]]+$/, "")
    if ($0 ~ /Tests$/) print
  }
' /tmp/kraigkit-xcodebuild-list.txt)

if [ -z "$schemes" ]; then
  schemes=$(awk '
    /^[[:space:]]*Schemes:/ { in_s = 1; next }
    in_s && /^[[:space:]]*$/ { exit }
    in_s {
      gsub(/^[[:space:]]+/, "")
      gsub(/[[:space:]]+$/, "")
      if ($0 ~ /-Package$/) print
    }
  ' /tmp/kraigkit-xcodebuild-list.txt)
fi

if [ -z "$schemes" ]; then
  echo "No test or package schemes were listed. See the xcodebuild -list output above." >&2
  exit 1
fi

derived="$(pwd)/build/DerivedData"
mkdir -p "$derived"
destination="platform=iOS Simulator,id=$udid"

old_ifs=$IFS
IFS='
'
for scheme in $schemes; do
  IFS=$old_ifs
  if [ -z "$scheme" ]; then
    continue
  fi
  echo "=== Test $scheme ==="
  xcodebuild test \
    -scheme "$scheme" \
    -destination "$destination" \
    -derivedDataPath "$derived" \
    -skipPackagePluginValidation \
    -skipMacroValidation \
    -parallel-testing-enabled NO \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    COMPILER_INDEX_STORE_ENABLE=NO
done
IFS=$old_ifs

echo "=== All test schemes passed ==="
