#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

CONTROLLER_NS="${SEALED_SECRETS_NS:-sealed-secrets}"
CONTROLLER_NAME="${SEALED_SECRETS_CONTROLLER:-sealed-secrets-controller}"
ENV_FILE="$SCRIPT_DIR/.env"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "Missing $ENV_FILE — copy env.gex.example to .env and fill in values." >&2
  exit 1
fi

if grep -F 'change-me' "$ENV_FILE" >/dev/null; then
  echo "error: $ENV_FILE still contains change-me placeholders — fill real values first." >&2
  exit 1
fi

if ! command -v kubeseal >/dev/null 2>&1; then
  echo "kubeseal is required (brew install kubeseal)." >&2
  exit 1
fi

SEAL_ENV="$(mktemp)"
GHCR_USER_FILE="$(mktemp)"
GHCR_PASS_FILE="$(mktemp)"
trap 'rm -f "$SEAL_ENV" "$GHCR_USER_FILE" "$GHCR_PASS_FILE"' EXIT

python3 - "$ENV_FILE" "$SEAL_ENV" "$GHCR_USER_FILE" "$GHCR_PASS_FILE" <<'PY'
from pathlib import Path
import sys

src, seal_env, user_file, pass_file = (Path(p) for p in sys.argv[1:])
vals = {}
for line in src.read_text().splitlines():
    s = line.strip()
    if not s or s.startswith("#") or "=" not in s:
        continue
    k, v = s.split("=", 1)
    vals[k] = v

key = vals.get("APCA_API_KEY_ID", "").strip()
secret = vals.get("APCA_API_SECRET_KEY", "").strip()
if not key or not secret:
    raise SystemExit("APCA_API_KEY_ID and APCA_API_SECRET_KEY required")

rows = [
    f"APCA_API_KEY_ID={key}",
    f"APCA_API_SECRET_KEY={secret}",
    f"ALPACA_MODE={vals.get('ALPACA_MODE', 'paper').strip() or 'paper'}",
]
seal_env.write_text("\n".join(rows) + "\n")

token = vals.get("GH_PACKAGES_TOKEN", "").strip()
if token:
    if not (token.startswith("ghp_") or token.startswith("github_pat_")):
        raise SystemExit("GH_PACKAGES_TOKEN must be a GitHub PAT (read:packages)")
    user_file.write_text(vals.get("GHCR_USERNAME", "jphillips05").strip() or "jphillips05")
    pass_file.write_text(token)
PY

echo "Sealing gex-secrets..."
kubectl create secret generic gex-secrets \
  --namespace=gex \
  --from-env-file="$SEAL_ENV" \
  --dry-run=client -o yaml \
  | kubeseal \
    --controller-namespace="$CONTROLLER_NS" \
    --controller-name="$CONTROLLER_NAME" \
    -o yaml > gex-secrets-sealed.yaml

if [[ -s "$GHCR_PASS_FILE" ]]; then
  echo "Sealing gex-ghcr-pull-secret..."
  kubectl create secret docker-registry gex-ghcr-pull-secret \
    --namespace=gex \
    --docker-server=ghcr.io \
    --docker-username="$(cat "$GHCR_USER_FILE")" \
    --docker-password="$(cat "$GHCR_PASS_FILE")" \
    --dry-run=client -o yaml \
    | kubeseal \
      --controller-namespace="$CONTROLLER_NS" \
      --controller-name="$CONTROLLER_NAME" \
      -o yaml > gex-ghcr-pull-secret-sealed.yaml
else
  echo "Skipping GHCR pull secret (set GH_PACKAGES_TOKEN in overlay .env)."
fi

echo "Done."
