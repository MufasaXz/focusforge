#!/usr/bin/env bash
# An explicit Shorebird release registers the patchable Play bundle. A plain
# flutter build cannot provide the updater engine, even with the same version.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# != 2 || ! $1 =~ ^(release|patch)$ || ! $2 =~ ^[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$ ]]; then
  echo 'Usage: tool/shorebird_android.sh release|patch VERSION+BUILD' >&2
  exit 2
fi
action="$1"
version="$2"
name="${version%+*}"
number="${version#*+}"
cli="${SHOREBIRD_BIN:-shorebird}"
if ! command -v "$cli" >/dev/null; then
  echo 'Install Shorebird or set SHOREBIRD_BIN to its executable.' >&2
  exit 1
fi
symbols="${FOCUSFORGE_SYMBOLS_DIR:-../focusforge-symbols/$version/$(date -u +%Y%m%dT%H%M%SZ)}"
install -d -m 700 "$symbols"
args=(--dart-define=FOCUSFORGE_PLAY=true
      "--dart-define=FOCUSFORGE_VERSION=$name"
      "--dart-define=FOCUSFORGE_BUILD=$number"
      "--split-debug-info=$symbols")
if [[ $action == release ]]; then
  # Shorebird always produces the Play AAB. Request its matching APK as well.
  "$cli" release android --obfuscate --artifact=apk "--flutter-version=${FOCUSFORGE_FLUTTER_VERSION:-3.50.2}" \
    "--build-name=$name" "--build-number=$number" "${args[@]}"
else
  "$cli" patch android --release-version="$version" "${args[@]}"
fi
