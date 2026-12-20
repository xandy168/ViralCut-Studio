#!/usr/bin/env bash
set -euo pipefail

# ViralCut Studio (爆剪工坊) — macOS Build, Test & Archive Verification Script
# Run this script on macOS 15+ with Xcode 16+ installed.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> [1/6] Checking macOS toolchain..."
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERROR: xcodebuild and XcodeGen require macOS (Darwin)." >&2
  exit 1
fi
command -v xcodebuild >/dev/null || { echo "ERROR: xcodebuild not found. Install Xcode from the App Store." >&2; exit 1; }
xcodebuild -version

if [[ "${1:-}" == "--regenerate" || ! -d "$ROOT_DIR/ViralCutStudio.xcodeproj" ]]; then
  echo "==> [2/6] Generating ViralCutStudio.xcodeproj from project.yml via XcodeGen..."
  command -v xcodegen >/dev/null || { echo "ERROR: xcodegen not found. Install via: brew install xcodegen" >&2; exit 1; }
  xcodegen --version
  xcodegen generate --spec project.yml
else
  echo "==> [2/6] Using existing ViralCutStudio.xcodeproj (pass --regenerate to rebuild from project.yml)."
fi

echo "==> [3/6] Building all module targets (Debug, CODE_SIGNING_ALLOWED=NO for CI check)..."
xcodebuild \
  -project ViralCutStudio.xcodeproj \
  -scheme ViralCutStudio \
  -configuration Debug \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  build

echo "==> [4/6] Running Unit Tests (ViralCutStudioTests)..."
xcodebuild \
  -project ViralCutStudio.xcodeproj \
  -scheme ViralCutStudio \
  -configuration Debug \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  test

echo "==> [5/6] Optional Archive check (requires DEVELOPMENT_TEAM set in Xcode)..."
if [[ -n "${DEVELOPMENT_TEAM:-}" ]]; then
  xcodebuild \
    -project ViralCutStudio.xcodeproj \
    -scheme ViralCutStudio \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -archivePath "$ROOT_DIR/build/ViralCutStudio.xcarchive" \
    DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" \
    archive
  echo "Archive created at $ROOT_DIR/build/ViralCutStudio.xcarchive"
else
  echo "Skipping Archive: set DEVELOPMENT_TEAM=<YOUR_TEAM_ID> to run Mac App Store Archive."
fi

echo "==> [6/6] Done! Open ViralCutStudio.xcodeproj in Xcode for signing, Organizer validation, and screenshots."
