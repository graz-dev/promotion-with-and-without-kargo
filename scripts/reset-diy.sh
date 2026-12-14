#!/usr/bin/env bash
# DIY pass back to 09:00: v1.0.0 everywhere, no PAYMENT_PROVIDER, no open DIY PRs.
set -euo pipefail
source "$(dirname "$0")/lib.sh"
require_tools

step "Closing DIY PRs and deleting diy/* branches"
close_prs_and_branches diy/

step "Resetting deploy/diy/* to $BASELINE_TAG without PAYMENT_PROVIDER"
repo="$(clone_repo)"
for env in dev staging prod; do
  yq -i --yaml-compact-seq-indent "(.images[] | select(.name == \"one-release\")).newTag = \"$BASELINE_TAG\"" \
    "$repo/deploy/diy/$env/kustomization.yaml"
  echo "$BASELINE_APP_ENV" > "$repo/deploy/diy/$env/app.env"
done
if git -C "$repo" diff --quiet; then
  echo "already at the baseline"
else
  git -C "$repo" commit -qam "reset: DIY back to the 09:00 baseline"
  git -C "$repo" push -q origin HEAD:main
  echo "pushed $(git -C "$repo" rev-parse --short HEAD)"
fi
rm -rf "$repo"

if kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then
  for env in dev staging prod; do
    step "Waiting for Argo CD: diy-$env"
    wait_for_app "diy-$env"
  done
fi

step "DIY pass is at 09:00"
