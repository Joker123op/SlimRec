#!/bin/bash
set -euo pipefail
if [[ -n "${PRISMREC_SDK:-}" ]]; then
    [[ -d "$PRISMREC_SDK" ]] || { echo "Missing SDK $PRISMREC_SDK" >&2; exit 1; }
    printf '%s\n' "$PRISMREC_SDK"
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
