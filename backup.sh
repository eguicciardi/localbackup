#!/usr/bin/env bash
# =============================================================================
# restic-backup — backup script powered by restic
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"

# ---------------------------------------------------------------------------
# Load .env
# ---------------------------------------------------------------------------
if [[ ! -f "$ENV_FILE" ]]; then
  echo "ERROR: .env file not found. Copy .env.example to .env and configure it." >&2
  exit 1
fi

# Export variables from .env (skip comments and empty lines)
set -o allexport
# shellcheck disable=SC1090
source "$ENV_FILE"
set +o allexport

# ---------------------------------------------------------------------------
# Validate required variables
# ---------------------------------------------------------------------------
: "${RESTIC_PASSWORD:?ERROR: RESTIC_PASSWORD is not set in .env}"
: "${BACKUP_REPO:?ERROR: BACKUP_REPO is not set in .env}"
: "${BACKUP_SOURCES:?ERROR: BACKUP_SOURCES is not set in .env}"

export RESTIC_REPOSITORY="$BACKUP_REPO"
export RESTIC_PASSWORD

# ---------------------------------------------------------------------------
# Check dependencies
# ---------------------------------------------------------------------------
if ! command -v restic &>/dev/null; then
  echo "ERROR: restic is not installed. Install it with: brew install restic" >&2
  exit 1
fi

# ---------------------------------------------------------------------------
# Check that the external disk is mounted
# ---------------------------------------------------------------------------
REPO_PARENT="$(dirname "$BACKUP_REPO")"
if [[ ! -d "$REPO_PARENT" ]]; then
  echo "ERROR: Destination path '$REPO_PARENT' does not exist." >&2
  echo "       Make sure the external disk is connected and mounted." >&2
  exit 1
fi

# ---------------------------------------------------------------------------
# Initialize repository if it doesn't exist yet
# ---------------------------------------------------------------------------
if ! restic snapshots &>/dev/null; then
  echo "Repository not found at '$BACKUP_REPO'. Initializing…"
  restic init
  echo "Repository initialized."
fi

# ---------------------------------------------------------------------------
# Build exclude arguments
# ---------------------------------------------------------------------------
EXCLUDE_ARGS=(
  "--exclude=node_modules"
  "--exclude=.node_modules"
)

if [[ -n "${BACKUP_EXCLUDE_EXTRA:-}" ]]; then
  for pattern in $BACKUP_EXCLUDE_EXTRA; do
    EXCLUDE_ARGS+=("--exclude=$pattern")
  done
fi

# ---------------------------------------------------------------------------
# Run backup
# ---------------------------------------------------------------------------
echo ""
echo "========================================="
echo " Starting backup — $(date '+%Y-%m-%d %H:%M:%S')"
echo "========================================="
echo " Repository : $BACKUP_REPO"
echo " Sources    : $BACKUP_SOURCES"
echo "========================================="
echo ""

# shellcheck disable=SC2086
restic backup \
  "${EXCLUDE_ARGS[@]}" \
  --exclude-caches \
  --verbose \
  $BACKUP_SOURCES

# ---------------------------------------------------------------------------
# Apply retention policy (optional — only if variables are set and > 0)
# ---------------------------------------------------------------------------
KEEP_ARGS=()

[[ "${RETENTION_HOURLY:-0}"  -gt 0 ]] && KEEP_ARGS+=("--keep-hourly"  "$RETENTION_HOURLY")
[[ "${RETENTION_DAILY:-0}"   -gt 0 ]] && KEEP_ARGS+=("--keep-daily"   "$RETENTION_DAILY")
[[ "${RETENTION_WEEKLY:-0}"  -gt 0 ]] && KEEP_ARGS+=("--keep-weekly"  "$RETENTION_WEEKLY")
[[ "${RETENTION_MONTHLY:-0}" -gt 0 ]] && KEEP_ARGS+=("--keep-monthly" "$RETENTION_MONTHLY")

if [[ ${#KEEP_ARGS[@]} -gt 0 ]]; then
  echo ""
  echo "Applying retention policy…"
  restic forget --prune "${KEEP_ARGS[@]}"
fi

echo ""
echo "Backup completed successfully — $(date '+%Y-%m-%d %H:%M:%S')"
