#!/bin/zsh
# One command from code on GitHub to a build in TestFlight:
#   ./scripts/ship.sh
# Pulls main, regenerates the Xcode project, archives a Release build (the Sentry symbol upload
# runs as part of it), and uploads it to App Store Connect using the Apple account signed into
# Xcode. The build number comes from project.yml (CURRENT_PROJECT_VERSION), which Claude bumps.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"

step() { print -P "\n%F{magenta}▸ $1%f" }

step "Pulling the latest code"
git pull --ff-only

step "Generating the Xcode project"
command -v xcodegen >/dev/null || { echo "xcodegen not found: brew install xcodegen"; exit 1; }
xcodegen generate --quiet

VERSION=$(sed -n 's/^ *MARKETING_VERSION: *"\([^"]*\)".*/\1/p' project.yml | head -1)
BUILD=$(sed -n 's/^ *CURRENT_PROJECT_VERSION: *"\([^"]*\)".*/\1/p' project.yml | head -1)
STAMP=$(date +%Y-%m-%d)
ARCHIVE="$HOME/Library/Developer/Xcode/Archives/$STAMP/Crumblebake $VERSION ($BUILD).xcarchive"

step "Archiving $VERSION ($BUILD)  (a few minutes)"
xcodebuild -quiet \
  -project Crumb.xcodeproj -scheme Crumb -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" \
  -allowProvisioningUpdates \
  archive

step "Uploading to App Store Connect"
rm -rf build/export
xcodebuild -quiet -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportOptionsPlist scripts/ExportOptions.plist \
  -exportPath build/export \
  -allowProvisioningUpdates

# Tell Patch about this exact build, so over-the-air fixes can target it.
if command -v patchcli >/dev/null && [ -f .Patch.yml ]; then
  step "Registering this build with Patch"
  patchcli fingerprint register || echo "warning: Patch fingerprint registration failed; run 'patchcli fingerprint register' before releasing a fix for this build"
fi

step "Done: $VERSION ($BUILD) is uploaded. TestFlight will email you when it's processed (10–30 min)."
echo "The archive is also in Xcode's Organizer."
