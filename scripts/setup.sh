#!/usr/bin/env bash
# From nothing to 09:00 in both worlds. Safe to run again.
# Needs: GITHUB_PAT (Kargo's fine-grained token), gh logged in with the scopes below.
set -euo pipefail
source "$(dirname "$0")/lib.sh"
require_tools
require_gh_scopes
# GITHUB_PAT can live in .env at the repo root (git-ignored), so it survives teardown.sh.
if [ -f "$ROOT/.env" ]; then set -a; source "$ROOT/.env"; set +a; fi
: "${GITHUB_PAT:?set GITHUB_PAT in .env or in the environment, see README}"

step "Allowing GitHub Actions to open pull requests (needed by promote.yaml)"
gh api -X PUT "repos/$REPO/actions/permissions/workflow" -F can_approve_pull_request_reviews=true

# --- Images -------------------------------------------------------------------
# Released in this order so that every run changes dev and dev ends on v1.0.0.
for version in 1.1.0 1.2.0 1.0.0; do
  step "Image $DIY_IMAGE:v$version"
  if succeeded_before release.yaml "release v$version"; then
    echo "already released"
  else
    run_workflow release.yaml "release v$version" -f version="$version"
  fi
done

step "Image $KARGO_IMAGE:$BASELINE_TAG"
if succeeded_before land-image.yaml "land-image $BASELINE_TAG"; then
  echo "already landed"
else
  "$ROOT/scripts/land-image.sh" "${BASELINE_TAG#v}"
fi

step "Checking that both image packages are public"
for image in "$DIY_IMAGE" "$KARGO_IMAGE"; do
  public_image "$image" "$BASELINE_TAG" ||
    die "make https://github.com/users/$OWNER/packages/container/package/${image##*/} public (Package settings > Change visibility), then run setup.sh again"
done

# --- Cluster ------------------------------------------------------------------
step "kind cluster $CLUSTER"
if kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then
  echo "exists"
else
  kind create cluster --image "$KIND_NODE_IMAGE" --config "$ROOT/cluster/kind.yaml" --wait 120s
fi

step "Pre-loading $CURL_IMAGE"
# Only the node's platform: kind cannot load multi-platform images from Docker's containerd store.
platform="linux/$(kc get nodes -o jsonpath='{.items[0].status.nodeInfo.architecture}')"
docker pull -q --platform "$platform" "$CURL_IMAGE" >/dev/null
archive="$(mktemp -d)/curl.tar"
docker save --platform "$platform" -o "$archive" "$CURL_IMAGE"
kind load image-archive "$archive" --name "$CLUSTER"

step "Installing cert-manager"
helm upgrade --install cert-manager cert-manager --kube-context "$CONTEXT" \
  --repo https://charts.jetstack.io --version "$CERT_MANAGER_CHART_VERSION" \
  --namespace cert-manager --create-namespace \
  --set crds.enabled=true --wait

step "Installing Argo CD (UI on http://localhost:31080, admin / admin)"
helm upgrade --install argocd argo-cd --kube-context "$CONTEXT" \
  --repo https://argoproj.github.io/argo-helm --version "$ARGOCD_CHART_VERSION" \
  --namespace argocd --create-namespace \
  --set 'configs.secret.argocdServerAdminPassword=$2a$10$5vm8wXaSdbuff0m9l21JdevzXBzJFPCi8sy6OOnpZMAG.fOXL7jvO' \
  --set 'configs.cm.timeout\.reconciliation=30s' \
  --set dex.enabled=false \
  --set notifications.enabled=false \
  --set server.service.type=NodePort \
  --set server.service.nodePortHttp=31080 \
  --set 'server.extraArgs={--insecure}' \
  --wait

step "Installing Argo Rollouts (runs Kargo's verification AnalysisRuns)"
helm upgrade --install argo-rollouts argo-rollouts --kube-context "$CONTEXT" \
  --repo https://argoproj.github.io/argo-helm --version "$ARGO_ROLLOUTS_CHART_VERSION" \
  --namespace argo-rollouts --create-namespace --wait

step "Installing Kargo (UI on http://localhost:31081, password admin)"
helm upgrade --install kargo oci://ghcr.io/akuity/kargo-charts/kargo --kube-context "$CONTEXT" \
  --version "$KARGO_VERSION" \
  --namespace kargo --create-namespace \
  --set api.service.type=NodePort \
  --set api.service.nodePort=31081 \
  --set api.tls.enabled=false \
  --set 'api.adminAccount.passwordHash=$pbkdf2-sha256$600000$Fc8fnFyUR9wjfx7Mu0BuEA$IIOU/KwMqEZuFpq0uAGwJTLTgrI0Ep8g7p.XRgId3Ks' \
  --set api.adminAccount.tokenSigningKey=iwishtowashmyirishwristwatch \
  --wait

# --- Argo CD Applications and Kargo pipeline ----------------------------------
step "Argo CD Applications"
kc apply -f "$ROOT/argocd/diy-apps.yaml" -f "$ROOT/argocd/kargo-apps.yaml"

step "Kargo Project and Git credential"
kc apply -f "$ROOT/kargo/project.yaml"
wait_for 60 "the $PROJECT namespace" kc get namespace "$PROJECT"
kc -n "$PROJECT" create secret generic one-release-repo \
  --from-literal=repoURL="https://github.com/$REPO.git" \
  --from-literal=username="$OWNER" \
  --from-literal=password="$GITHUB_PAT" \
  --dry-run=client -o yaml |
  kc label --local -f - kargo.akuity.io/cred-type=git -o yaml |
  kc apply -f -

step "Kargo Warehouse, PromotionTask, AnalysisTemplate and Stages"
kc apply -f "$ROOT/kargo/warehouse.yaml" -f "$ROOT/kargo/promotion-task.yaml" \
  -f "$ROOT/kargo/smoke-test.yaml" -f "$ROOT/kargo/stages.yaml"

# --- 09:00 --------------------------------------------------------------------
"$ROOT/scripts/reset-diy.sh"
"$ROOT/scripts/reset-kargo.sh"

step "Ready"
cat <<EOF
Argo CD   http://localhost:31080   (admin / admin)
Kargo     http://localhost:31081   (password: admin)
DIY       dev http://localhost:30091   staging http://localhost:30092   prod http://localhost:30093
Kargo     dev http://localhost:30081   staging http://localhost:30082   prod http://localhost:30083
EOF
