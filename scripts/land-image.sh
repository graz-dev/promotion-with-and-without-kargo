#!/usr/bin/env bash
# Stands in for "CI pushed a new image" in the Kargo pass: runs the land-image workflow,
# which copies the already built one-release-diy:v<version> to one-release-kargo:v<version>.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

version=${1:?usage: land-image.sh <version>, e.g. 1.1.0}
require_tools
require_gh_scopes

step "Landing $KARGO_IMAGE:v$version"
run_workflow land-image.yaml "land-image v$version" -f version="$version"
echo "$KARGO_IMAGE:v$version"
