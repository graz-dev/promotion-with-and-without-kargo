#!/usr/bin/env bash
# Deletes the demo cluster. GitHub (repo, packages) is left as it is.
set -euo pipefail
source "$(dirname "$0")/lib.sh"
require_tools

step "Deleting kind cluster $CLUSTER"
kind delete cluster --name "$CLUSTER"
