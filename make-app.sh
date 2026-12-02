#!/bin/bash
# Builds Roomy.app next to this script. Free signing (ad hoc): runs on this Mac.
# Sharing it with others needs an Apple Developer ID signature and notarization.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
./.build/release/Roomy --selftest
rm -rf Roomy.app
mkdir -p Roomy.app/Contents/MacOS
cp .build/release/Roomy Roomy.app/Contents/MacOS/Roomy
cat > Roomy.app/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Roomy</string>
  <key>CFBundleIdentifier</key><string>app.roomy.buddy</string>
  <key>CFBundleExecutable</key><string>Roomy</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSDownloadsFolderUsageDescription</key><string>Roomy looks for old installers in Downloads.</string>
</dict></plist>
PLIST
codesign --force --sign - Roomy.app
echo "built $(pwd)/Roomy.app"
