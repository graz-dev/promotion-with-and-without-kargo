#!/usr/bin/env bash
# Kargo pass back to 09:00: dev, staging and prod all on one baseline Freight
# (image v1.0.0 + config without PAYMENT_PROVIDER), and no other Freight.
set -euo pipefail
source "$(dirname "$0")/lib.sh"
require_tools
require_gh_scopes
kargo_login

step "Closing Kargo PRs and deleting kargo/* branches"
close_prs_and_branches kargo/

step "Deleting v1.1.0 and v1.2.0 from $KARGO_IMAGE"
if public_image "$KARGO_IMAGE" v1.1.0 || public_image "$KARGO_IMAGE" v1.2.0; then
  run_workflow delete-image.yaml "delete-image v1.1.0 v1.2.0" -f tags="v1.1.0 v1.2.0"
else
  echo "not there"
fi

step "Resetting config/app.env (no PAYMENT_PROVIDER)"
repo="$(clone_repo)"
echo "$BASELINE_APP_ENV" > "$repo/config/app.env"
if git -C "$repo" diff --quiet; then
  echo "already at the baseline"
else
  git -C "$repo" commit -qam "reset: config back to the 09:00 baseline"
  git -C "$repo" push -q origin HEAD:main
fi
config_commit="$(git -C "$repo" log -1 --format=%H -- config)"
rm -rf "$repo"

# The baseline Freight is the image $BASELINE_TAG plus the latest commit that touched config/.
baseline_freight() {
  kc -n "$PROJECT" get freight -o json | yq -p json \
    ".items[] | select(.images[0].tag == \"$BASELINE_TAG\" and .commits[0].id == \"$config_commit\") | .metadata.name"
}
has_baseline_freight() { [ -n "$(baseline_freight)" ]; }

step "Waiting for the baseline Freight ($BASELINE_TAG + config ${config_commit:0:7})"
kargo refresh warehouse --project "$PROJECT" one-release --wait >/dev/null
wait_for 300 "the baseline Freight" has_baseline_freight
freight="$(baseline_freight)"
echo "$freight"

freight_field() { # <path under .status>
  kc -n "$PROJECT" get freight "$freight" -o json | yq -p json ".status.$1 // \"\""
}
in_stage() { [ -n "$(freight_field "currentlyIn.$1")" ]; }
in_and_verified() { in_stage "$1" && [ -n "$(freight_field "verifiedIn.$1")" ]; }

# prod promotes through a PR: merge it when Kargo opens it.
in_prod_merging_pr() {
  local pr
  pr="$(gh pr list --repo "$REPO" --state open --json number,headRefName \
    --jq '.[] | select(.headRefName | startswith("kargo/")) | .number')"
  if [ -n "$pr" ]; then
    gh pr merge "$pr" --repo "$REPO" --merge --delete-branch >/dev/null
    echo "merged PR #$pr" >&2
    kargo refresh stage --project "$PROJECT" prod >/dev/null
  fi
  in_stage prod
}

for stage in dev staging prod; do
  step "Promoting the baseline Freight to $stage"
  if in_stage "$stage"; then
    echo "already there"
  else
    kargo promote --project "$PROJECT" --freight "$freight" --stage "$stage" >/dev/null
  fi
  case $stage in
    prod) wait_for 600 "prod (merging the PR)" in_prod_merging_pr ;;
    *)    wait_for 600 "$stage to run and verify the baseline" in_and_verified "$stage" ;;
  esac
done

step "Deleting every other Freight and their Promotions"
for f in $(kc -n "$PROJECT" get freight -o name); do
  [ "$f" = "freight.kargo.akuity.io/$freight" ] || kc -n "$PROJECT" delete "$f"
done
for p in $(kc -n "$PROJECT" get promotions -o json | yq -p json ".items[] | select(.spec.freight != \"$freight\") | .metadata.name"); do
  kc -n "$PROJECT" delete promotion "$p" >/dev/null
done

# A manual rollback in dev (the 14:00 moment) puts dev auto-promotion on hold.
# Promoting the Warehouse's current candidate (now the baseline) lifts it.
dev_ready() {
  [ "$(kc -n "$PROJECT" get stage dev -o jsonpath='{.status.autoPromotionHolds}{.status.currentPromotion}')" = "" ] &&
    in_and_verified dev
}
if [ -n "$(kc -n "$PROJECT" get stage dev -o jsonpath='{.status.autoPromotionHolds}')" ]; then
  step "Resuming dev auto-promotion"
  kargo promote --project "$PROJECT" --warehouse one-release --stage dev >/dev/null
  sleep 5
  wait_for 600 "dev auto-promotion to resume" dev_ready
fi

step "Kargo pass is at 09:00 (Freight $freight in dev, staging and prod)"
