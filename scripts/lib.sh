# Shared by the scripts in this folder. Not meant to be run on its own.
# shellcheck shell=bash

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../versions.env
source "$ROOT/versions.env"

OWNER=graz-dev
REPO=graz-dev/promotion-with-and-without-kargo
CLUSTER=one-release
CONTEXT=kind-one-release
PROJECT=one-release
DIY_IMAGE=ghcr.io/$OWNER/one-release-diy
KARGO_IMAGE=ghcr.io/$OWNER/one-release-kargo
KARGO_URL=http://localhost:31081
BASELINE_TAG=v1.0.0
BASELINE_APP_ENV="LOG_LEVEL=info"

step() { printf '\n==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

require_tools() {
  local missing=()
  for t in kind kubectl helm gh yq kargo git docker curl; do
    command -v "$t" >/dev/null || missing+=("$t")
  done
  [ ${#missing[@]} -eq 0 ] || die "missing tools: ${missing[*]}"
}

# The scripts push to the repo and start workflows with your `gh` login.
# Images are pushed and deleted by workflows, with their own GITHUB_TOKEN.
require_gh_scopes() {
  local scopes
  scopes="$(gh auth status 2>&1)"
  for s in repo workflow; do
    grep -q "'$s'" <<<"$scopes" || die "gh token lacks the '$s' scope: run gh auth refresh -s $s"
  done
}

kc() { kubectl --context "$CONTEXT" "$@"; }

# run_workflow <file> <run name> [-f key=value...]: start a workflow and wait until it succeeds.
run_workflow() {
  local file=$1 name=$2 before id=""; shift 2
  before="$(latest_run "$file")"
  gh workflow run "$file" --repo "$REPO" "$@" >/dev/null
  for _ in $(seq 1 30); do
    [ "$(latest_run "$file")" -gt "$before" ] && id="$(latest_run "$file")" && break
    sleep 2
  done
  [ -n "$id" ] || die "$name did not start"
  echo "$name started:"
  echo "  https://github.com/$REPO/actions/runs/$id"
  gh run watch "$id" --repo "$REPO" --exit-status >/dev/null || die "$name failed"
}
latest_run() {
  gh run list --repo "$REPO" --workflow "$1" --limit 1 --json databaseId --jq '.[0].databaseId // 0'
}
# succeeded_before <file> <run name>
succeeded_before() {
  [ "$(gh run list --repo "$REPO" --workflow "$1" --status success --limit 100 \
    --json displayTitle --jq "any(.[]; .displayTitle == \"$2\")")" = true ]
}

# public_image <image> <tag>: true if anyone can pull it (what kind and the Warehouse need).
public_image() {
  local repo=${1#ghcr.io/} token
  token="$(curl -fsS "https://ghcr.io/token?scope=repository:$repo:pull" | yq -p json .token)" || return 1
  curl -fsSI -o /dev/null -H "Authorization: Bearer $token" \
    -H "Accept: application/vnd.oci.image.index.v1+json,application/vnd.oci.image.manifest.v1+json" \
    "https://ghcr.io/v2/$repo/manifests/$2"
}

# wait_for <seconds> <description> <command...>: retry the command every 5s.
wait_for() {
  local timeout=$1 what=$2; shift 2
  local deadline=$((SECONDS + timeout))
  until "$@" >/dev/null 2>&1; do
    [ $SECONDS -lt $deadline ] || die "timed out after ${timeout}s waiting for $what"
    sleep 5
  done
}

# A fresh clone of the repo in a temp dir, so scripts never touch your working copy.
clone_repo() {
  local dir
  dir="$(mktemp -d)"
  gh repo clone "$REPO" "$dir" -- --quiet
  git -C "$dir" config user.name "$(gh api user --jq .login)"
  git -C "$dir" config user.email "$(gh api user --jq '.id|tostring')+$(gh api user --jq .login)@users.noreply.github.com"
  echo "$dir"
}

kargo_login() {
  kargo login "$KARGO_URL" --admin --password admin >/dev/null
}

# Ask Argo CD to look at Git now, then wait until the Application is Synced and Healthy.
wait_for_app() {
  local app=$1
  kc -n argocd annotate application "$app" argocd.argoproj.io/refresh=normal --overwrite >/dev/null
  wait_for 120 "$app to refresh" app_refreshed "$app"
  wait_for 300 "$app to be Synced and Healthy" app_synced_and_healthy "$app"
}
app_refreshed() {
  [ -z "$(kc -n argocd get application "$1" -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/refresh}')" ]
}
app_synced_and_healthy() {
  [ "$(kc -n argocd get application "$1" -o jsonpath='{.status.sync.status}/{.status.health.status}')" = "Synced/Healthy" ]
}

# Close open PRs whose branch starts with $1 and delete every branch with that prefix.
close_prs_and_branches() {
  local prefix=$1 pr ref
  for pr in $(gh pr list --repo "$REPO" --state open --limit 100 --json number,headRefName \
      --jq ".[] | select(.headRefName | startswith(\"$prefix\")) | .number"); do
    gh pr close "$pr" --repo "$REPO" --delete-branch >/dev/null
    echo "closed PR #$pr"
  done
  for ref in $(gh api "repos/$REPO/git/matching-refs/heads/$prefix" --jq '.[].ref'); do
    gh api -X DELETE "repos/$REPO/git/$ref" >/dev/null
    echo "deleted branch ${ref#refs/heads/}"
  done
}
