#!/usr/bin/env bash
# Create (or update) the Kubernetes Secret holding BookDNA's API keys.
#
# Reads ANTHROPIC_API_KEY (required) and BRAINTRUST_API_KEY (optional) from the
# environment, or from an env file given as the first argument:
#   deploy/create-secret.sh backend/.env
#
# The keys are never printed and never appear on a command line (where `ps` or
# shell history could see them). Each one is written to a file in a private
# temporary directory (readable only by you), handed to kubectl as
# --from-file, and deleted when the script exits, even on error.
set -euo pipefail

if [[ $# -ge 1 ]]; then
  set -a; source "$1"; set +a     # export every VAR=value in the file
fi

name="${SECRET_NAME:-bookdna-secrets}"

if [[ -z "${ANTHROPIC_API_KEY:-}" ]]; then
  echo "ANTHROPIC_API_KEY is not set" >&2
  exit 1
fi

umask 077
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Each file name becomes a key in the Secret; its contents become the value.
printf %s "$ANTHROPIC_API_KEY" > "$tmp/ANTHROPIC_API_KEY"
if [[ -n "${BRAINTRUST_API_KEY:-}" ]]; then
  printf %s "$BRAINTRUST_API_KEY" > "$tmp/BRAINTRUST_API_KEY"
fi

# "create --dry-run=client -o yaml | apply" = create it, or update it if it
# already exists. The YAML (with base64 keys) goes straight into the pipe,
# never to the terminal.
kubectl create secret generic "$name" --from-file="$tmp" --dry-run=client -o yaml \
  | kubectl apply -f - >/dev/null

echo "Secret '$name' is set with keys: $(kubectl get secret "$name" -o go-template='{{range $k, $v := .data}}{{$k}} {{end}}')"
