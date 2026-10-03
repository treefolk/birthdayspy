#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
DESTINATION="${DESTINATION:-platform=iOS Simulator,name=iPhone 16 Pro}"
xcodebuild test -project HappyBirthdayTracker.xcodeproj -scheme HappyBirthdayTracker \
  -destination "$DESTINATION" -parallel-testing-enabled NO "$@"
xcodebuild build -project HappyBirthdayTracker.xcodeproj -scheme HappyBirthdayTracker \
  -configuration Release -destination 'generic/platform=iOS Simulator'
