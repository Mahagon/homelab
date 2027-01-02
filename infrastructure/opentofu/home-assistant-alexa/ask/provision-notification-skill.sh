#!/usr/bin/env bash
# Creates or updates the private notification skill (yellow ring) via ASK CLI v2
# and stores its messaging credentials in the home-assistant/alexa-notify Secret.
# The credentials are not written to disk, echoed, or passed as an argument.
set -euo pipefail

usage() {
  echo "Usage: provision-notification-skill.sh [--skill-id ID] [--ask-profile NAME] [--kube-context CONTEXT]"
}

die() { echo "error: $*" >&2; exit 1; }

skill_id="" ask_profile="default" kube_context=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skill-id) skill_id="${2:?}"; shift 2 ;;
    --ask-profile) ask_profile="${2:?}"; shift 2 ;;
    --kube-context) kube_context="${2:?}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "unknown argument: $1" ;;
  esac
done

[[ -z "$skill_id" || "$skill_id" =~ ^amzn1\.ask\.skill\.[0-9a-fA-F-]{36}$ ]] \
  || die "--skill-id is not a valid Alexa skill ID."
command -v ask >/dev/null \
  || die "ASK CLI v2 is not installed. Run 'npm install --global ask-cli@2' and then 'ask configure'."
command -v jq >/dev/null || die "jq is required."

kubectl_args=(--namespace home-assistant)
[[ -z "$kube_context" ]] || kubectl_args+=(--context "$kube_context")
kubectl "${kubectl_args[@]}" get deployment home-assistant >/dev/null \
  || die "The home-assistant Deployment is not reachable."

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
manifest_path="$script_dir/notification-skill.json"
model_path="$script_dir/notification-model.de-DE.json"

smapi() { ask smapi "$@" --profile "$ask_profile"; }

# Waits until Amazon has processed the given resource (manifest, interactionModel).
wait_for() {
  local resource="$1" filter="$2" status
  for _ in {1..60}; do
    status="$(smapi get-skill-status --skill-id "$skill_id" --resource "$resource" | jq -r "$filter // empty")"
    case "$status" in
      SUCCEEDED) return 0 ;;
      FAILED) smapi get-skill-status --skill-id "$skill_id" --resource "$resource" >&2
              die "Amazon rejected the $resource." ;;
    esac
    sleep 3
  done
  die "Timed out waiting for the $resource."
}

if [[ -z "$skill_id" ]]; then
  skill_id="$(smapi create-skill-for-vendor --manifest "file:$manifest_path" | jq -r '.skillId // empty')"
  [[ -n "$skill_id" ]] || die "ASK CLI did not return a skill ID."
else
  smapi update-skill-manifest --skill-id "$skill_id" --stage development --manifest "file:$manifest_path"
fi
echo "Skill ID: $skill_id"
wait_for manifest '.manifest.lastUpdateRequest.status'

smapi set-interaction-model --skill-id "$skill_id" --stage development --locale de-DE \
  --interaction-model "file:$model_path"
wait_for interactionModel '.interactionModel["de-DE"].lastUpdateRequest.status'

smapi set-skill-enablement --skill-id "$skill_id" --stage development

smapi get-skill-credentials --skill-id "$skill_id" | jq -ce '
  .skillMessagingCredentials
  | select(.clientId and .clientSecret)
  | {
      apiVersion: "v1", kind: "Secret",
      metadata: {name: "alexa-notify", namespace: "home-assistant"},
      type: "Opaque",
      data: {"client-id": (.clientId | @base64), "client-secret": (.clientSecret | @base64)}
    }' | kubectl "${kubectl_args[@]}" apply -f - \
  || die "Could not store the skill credentials."

kubectl "${kubectl_args[@]}" rollout restart deployment/home-assistant
kubectl "${kubectl_args[@]}" rollout status deployment/home-assistant --timeout=10m
echo "Now allow notifications: Alexa app > More > Skills & Games > Your Skills > Dev > Müllabfuhr > Settings."
