#!/bin/bash
set -euo pipefail
if [[ -n "${SLIMREC_SDK:-}" ]]; then
    [[ -d "$SLIMREC_SDK" ]] || { echo "Missing SDK $SLIMREC_SDK" >&2; exit 1; }
    printf '%s\n' "$SLIMREC_SDK"
    exit 0
fi
sdk="$(xcrun --sdk macosx --show-sdk-path)"
# Some standalone CLT installations ship the 27.x SDK without SwiftUI's macro plug-in.
if [[ "$sdk" == /Library/Developer/CommandLineTools/SDKs/* ]] &&
   [[ "$(xcrun --sdk macosx --show-sdk-version)" == 27.* ]] &&
   [[ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
    sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi
printf '%s\n' "$sdk"
