#!/usr/bin/env bash
# deploy.sh — Build release APK, update web download link, push both repos.
# Usage: bash deploy.sh

set -e

MOBILE_DIR="$(cd "$(dirname "$0")" && pwd)"
WEB_DIR="/c/xampp/htdocs/nms"
APK_SRC="$MOBILE_DIR/build/app/outputs/flutter-apk/app-release.apk"
APK_DST="$WEB_DIR/public/nms.apk"

echo "==> Building release APK..."
cd "$MOBILE_DIR"
flutter build apk --release

echo "==> Copying APK to web server..."
cp "$APK_SRC" "$APK_DST"
echo "    Copied to $APK_DST"

echo "==> Pushing mobile repo..."
git add -A
git diff --cached --quiet || git commit -m "chore: release build $(date '+%Y-%m-%d %H:%M')

Co-Authored-By: Claude Sonnet 4.6 <noreply@anthropic.com>"
git push origin master

echo "==> Pushing web repo (updated APK)..."
cd "$WEB_DIR"
git add public/nms.apk
git diff --cached --quiet || git commit -m "chore: update bundled APK $(date '+%Y-%m-%d %H:%M')

Co-Authored-By: Claude Sonnet 4.6 <noreply@anthropic.com>"
git push origin master

echo ""
echo "Done! APK deployed and both repos pushed."
echo "Download link is now up to date."
