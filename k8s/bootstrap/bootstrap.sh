#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# Bootstrap Flux on K3s
# Run from your workstation with kubectl configured
#
# Environment variables (will prompt if not set):
#   DOMAIN        - your domain, e.g. example.com
#   EMAIL         - ACME/Let's Encrypt email, e.g. you@example.com
#   KUBE_CONTEXT  - kube context to use (default: default)
#
# DOMAIN and EMAIL are stored in a cluster Secret and filled into
# the manifests by Flux - they are never written to git.
# ============================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FLUX_DIR="$SCRIPT_DIR/../flux/flux-system"

# ---- Gather configuration ----

KUBE_CONTEXT="${KUBE_CONTEXT:-default}"

kubectl config get-contexts "$KUBE_CONTEXT" &>/dev/null || {
  echo "Error: kube context '$KUBE_CONTEXT' not found. Available contexts:"
  kubectl config get-contexts -o name
  exit 1
}

# Pin every call to the selected context without changing the user's current one.
kubectl() { command kubectl --context "$KUBE_CONTEXT" "$@"; }

# Print a JSON document built from environment variables, so secret values are
# escaped correctly and never appear in a process's argument list.
json_from_env() { python3 -c "$1"; }

# Try to read DOMAIN/EMAIL from an existing cluster secret before prompting
if [[ -z "${DOMAIN:-}" ]] || [[ -z "${EMAIL:-}" ]]; then
  if kubectl get secret homelab-config --namespace flux-system &>/dev/null; then
    DOMAIN="${DOMAIN:-$(kubectl get secret homelab-config --namespace flux-system -o jsonpath='{.data.DOMAIN}' | base64 -d)}"
    EMAIL="${EMAIL:-$(kubectl get secret homelab-config --namespace flux-system -o jsonpath='{.data.EMAIL}' | base64 -d)}"
  fi
fi
if [[ -z "${DOMAIN:-}" ]]; then
  read -rp "Domain (e.g. example.com): " DOMAIN
fi
if [[ -z "${EMAIL:-}" ]]; then
  read -rp "ACME email (e.g. you@example.com): " EMAIL
fi

if [[ ! "$DOMAIN" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ ]]; then
  echo "Error: DOMAIN must be a plain hostname, got '$DOMAIN'" >&2
  exit 1
fi
if [[ ! "$EMAIL" =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+$ ]]; then
  echo "Error: EMAIL must be a plain address, got '$EMAIL'" >&2
  exit 1
fi

# ---- Bootstrap ----

echo "==> Installing the Flux controllers..."
kubectl apply --server-side -f "$FLUX_DIR/components.yaml"
for controller in source-controller kustomize-controller helm-controller; do
  kubectl --namespace flux-system rollout status "deployment/$controller" --timeout=5m
done

if kubectl get secret homelab-config --namespace flux-system &>/dev/null; then
  echo "==> homelab-config secret already exists, skipping."
else
  echo "==> Storing domain config in cluster (never written to git)..."
  kubectl create secret generic homelab-config \
    --namespace flux-system \
    --from-literal=DOMAIN="$DOMAIN" \
    --from-literal=EMAIL="$EMAIL" \
    --dry-run=client -o yaml | kubectl apply -f -
fi

kubectl create namespace cert-manager --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace external-dns --dry-run=client -o yaml | kubectl apply -f -

_cf_external_dns_exists=false
_cf_cert_manager_exists=false
kubectl get secret cloudflare-api-token --namespace external-dns &>/dev/null && _cf_external_dns_exists=true
kubectl get secret cloudflare-api-token --namespace cert-manager &>/dev/null && _cf_cert_manager_exists=true

if [[ "$_cf_external_dns_exists" == "true" && "$_cf_cert_manager_exists" == "true" ]]; then
  echo "==> cloudflare-api-token secrets already exist, skipping."
else
  echo "==> Creating Cloudflare API token secret for external-dns and cert-manager..."
  echo ""
  echo "Please provide your Cloudflare API token"
  echo "(needs Zone:DNS:Edit + Zone:Zone:Read permissions):"
  read -rsp "  Cloudflare API Token: " CF_TOKEN
  echo ""

  if [[ "$_cf_external_dns_exists" == "false" ]]; then
    kubectl create secret generic cloudflare-api-token \
      --namespace external-dns \
      --from-file=api-token=<(printf '%s' "$CF_TOKEN") \
      --dry-run=client -o yaml | kubectl apply -f -
  fi

  if [[ "$_cf_cert_manager_exists" == "false" ]]; then
    kubectl create secret generic cloudflare-api-token \
      --namespace cert-manager \
      --from-file=api-token=<(printf '%s' "$CF_TOKEN") \
      --dry-run=client -o yaml | kubectl apply -f -
  fi
fi

kubectl create namespace paperless --dry-run=client -o yaml | kubectl apply -f -

if kubectl get secret paperless-github-oauth --namespace paperless &>/dev/null; then
  echo "==> paperless-github-oauth secret already exists, skipping."
else
  echo "==> Configuring GitHub OAuth for Paperless-ngx..."
  echo ""
  echo "Create a GitHub OAuth App at https://github.com/settings/developers"
  echo "  Homepage URL:  https://paperless.${DOMAIN}"
  echo "  Callback URL:  https://paperless.${DOMAIN}/accounts/github/login/callback/"
  echo ""
  read -rp "  GitHub OAuth Client ID: " PAPERLESS_GH_CLIENT_ID
  read -rsp "  GitHub OAuth Client Secret: " PAPERLESS_GH_CLIENT_SECRET
  echo ""

  export PAPERLESS_GH_CLIENT_ID PAPERLESS_GH_CLIENT_SECRET
  # Built in a variable first: set -e does not see failures inside <(...).
  _providers_json="$(json_from_env 'import json, os; print(json.dumps({"github": {"APP": {
      "client_id": os.environ["PAPERLESS_GH_CLIENT_ID"],
      "secret": os.environ["PAPERLESS_GH_CLIENT_SECRET"], "key": ""}}}))')"
  unset PAPERLESS_GH_CLIENT_SECRET
  kubectl create secret generic paperless-github-oauth \
    --namespace paperless \
    --from-file=providers-json=<(printf '%s' "$_providers_json") \
    --dry-run=client -o yaml | kubectl apply -f -
  unset _providers_json
fi

kubectl create namespace grafana-alloy --dry-run=client -o yaml | kubectl apply -f -

if kubectl get secret grafana-cloud-credentials --namespace grafana-alloy &>/dev/null; then
  _gc_otlp_url="$(kubectl get secret grafana-cloud-credentials --namespace grafana-alloy -o jsonpath='{.data.OTLP_URL}' 2>/dev/null)"
  _gc_otlp_username="$(kubectl get secret grafana-cloud-credentials --namespace grafana-alloy -o jsonpath='{.data.OTLP_USERNAME}' 2>/dev/null)"

  if [[ -n "$_gc_otlp_url" && -n "$_gc_otlp_username" ]]; then
    echo "==> grafana-cloud-credentials secret already includes OTLP credentials, skipping."
  else
    echo "==> Adding Grafana Cloud OTLP credentials to the existing secret..."
    echo ""
    echo "Find these at https://grafana.com -> your stack -> OpenTelemetry -> Configure"
    echo "The existing API token must include the traces:write scope."
    echo ""
    read -rp "  OTLP/gRPC endpoint (host:port): " GC_OTLP_URL
    read -rp "  OTLP username (instance ID): " GC_OTLP_USERNAME

    _gc_otlp_url_b64="$(printf '%s' "$GC_OTLP_URL" | base64 | tr -d '\n')"
    _gc_otlp_username_b64="$(printf '%s' "$GC_OTLP_USERNAME" | base64 | tr -d '\n')"
    kubectl patch secret grafana-cloud-credentials \
      --namespace grafana-alloy \
      --type merge \
      --patch-file <(printf '{"data":{"OTLP_URL":"%s","OTLP_USERNAME":"%s"}}' "$_gc_otlp_url_b64" "$_gc_otlp_username_b64")
  fi
else
  echo "==> Configuring Grafana Cloud credentials..."
  echo ""
  echo "Find these at https://grafana.com -> your stack -> Details"
  echo "The API token must include metrics:write, logs:write, and traces:write scopes."
  echo ""
  read -rsp "  Grafana Cloud API token (glc_...): " GC_API_KEY
  echo ""
  read -rp "  Prometheus remote write URL: " GC_METRICS_URL
  read -rp "  Prometheus username (instance ID): " GC_METRICS_USERNAME
  read -rp "  Loki push URL: " GC_LOGS_URL
  read -rp "  Loki username (instance ID): " GC_LOGS_USERNAME
  read -rp "  OTLP/gRPC endpoint (host:port): " GC_OTLP_URL
  read -rp "  OTLP username (instance ID): " GC_OTLP_USERNAME

  kubectl create secret generic grafana-cloud-credentials \
    --namespace grafana-alloy \
    --from-file=API_KEY=<(printf '%s' "$GC_API_KEY") \
    --from-literal=METRICS_URL="$GC_METRICS_URL" \
    --from-literal=METRICS_USERNAME="$GC_METRICS_USERNAME" \
    --from-literal=LOGS_URL="$GC_LOGS_URL" \
    --from-literal=LOGS_USERNAME="$GC_LOGS_USERNAME" \
    --from-literal=OTLP_URL="$GC_OTLP_URL" \
    --from-literal=OTLP_USERNAME="$GC_OTLP_USERNAME" \
    --dry-run=client -o yaml | kubectl apply -f -
fi

# Last, so that every Secret above exists before Flux deploys the apps.
echo "==> Starting the sync from git..."
kubectl apply --server-side -f "$FLUX_DIR/sync.yaml"

echo ""
echo "==> Bootstrap complete!"
echo "    Flux now deploys all apps. Watch the progress with:"
echo "    kubectl get kustomizations --namespace flux-system --watch"
