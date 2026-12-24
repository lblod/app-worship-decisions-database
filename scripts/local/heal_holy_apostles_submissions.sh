#!/usr/bin/env bash
# Heal only the 14 listed submissions. Dry-run by default.
# Execute: HEAL_ENDPOINT='http://host/heal-submission' "$0" --execute

set -euo pipefail

# 1. Exact work list: no database query and no full healing.
readonly SUBMISSION_URIS=(
  "http://data.lblod.info/submissions/6B216B21F8F80D4268F3EAF1"
  "http://data.lblod.info/submissions/6AA91C6E002A24C8DD7408DB"
  "http://data.lblod.info/submissions/6A5796423885EC191CCD7708"
  "http://data.lblod.info/submissions/6A3AD24332FA4A8C9F2E34DB"
  "http://data.lblod.info/submissions/6A3AD09E32FA4A8C9F2E34D9"
  "http://data.lblod.info/submissions/6A15CD3B7AEB968F8CFE8D52"
  "http://data.lblod.info/submissions/69CBC43A2BDECAA6EC8EF6D0"
  "http://data.lblod.info/submissions/695513E9952E274F200E5C58"
  "http://data.lblod.info/submissions/69550FC1952E274F200E5C52"
  "http://data.lblod.info/submissions/691E4267865C1788E2A68B2E"
  "http://data.lblod.info/submissions/691E40AA865C1788E2A68B2C"
  "http://data.lblod.info/submissions/691E3F44865C1788E2A68B2A"
  "http://data.lblod.info/submissions/69119896BFECD42AC242BF1F"
  "http://data.lblod.info/submissions/69119624BFECD42AC242BF1D"
)

# 2. Arguments: healing requires both --execute and an explicit endpoint.
MODE="dry-run"
case "${1:-}" in
  "") ;;
  --execute) MODE="execute" ;;
  -h|--help)
    echo "Usage: $0 [--execute]"
    echo "Dry-run by default. Execute requires HEAL_ENDPOINT=http://host/heal-submission"
    exit 0
    ;;
  *)
    echo "Unknown argument: $1 (expected only --execute)" >&2
    exit 2
    ;;
esac
if [[ $# -gt 1 ]]; then
  echo "Too many arguments (expected only --execute)" >&2
  exit 2
fi
if [[ "$MODE" == "execute" && -z "${HEAL_ENDPOINT:-}" ]]; then
  echo "HEAL_ENDPOINT is required with --execute" >&2
  exit 2
fi
HEAL_ENDPOINT="${HEAL_ENDPOINT:-http://submissions-dispatcher/heal-submission}"
if [[ ! "$HEAL_ENDPOINT" =~ ^https?://[^[:space:]]+/heal-submission$ ]]; then
  echo "HEAL_ENDPOINT must be an http(s) URL ending in /heal-submission" >&2
  exit 2
fi

# 3. Logging: keep console output and a unique log beside this script.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LOG_FILE="$SCRIPT_DIR/heal-holy-apostles-$(date -u +%Y%m%dT%H%M%SZ)-$$-$MODE.log"
exec > >(tee "$LOG_FILE") 2>&1

log() {
  printf '%s\n' "$*"
}

log "Started (UTC): $(date -u +%Y-%m-%dT%H:%M:%SZ)"
log "Mode: $MODE"
log "Submissions: ${#SUBMISSION_URIS[@]}"
log "Log file: $LOG_FILE"
if [[ "$MODE" == "execute" ]]; then
  log "Endpoint: $HEAL_ENDPOINT"
fi

# 4. Process every URI and record each outcome; do not stop at the first failure.
scheduled=0
failed=0
index=0
for uri in "${SUBMISSION_URIS[@]}"; do
  index=$((index + 1))
  prefix=$(printf '%02d/%02d' "$index" "${#SUBMISSION_URIS[@]}")

  if [[ "$MODE" == "dry-run" ]]; then
    log "$prefix DRY-RUN $uri"
    continue
  fi

  if response=$(curl --silent --show-error \
      --connect-timeout 5 --max-time 30 \
      --get "$HEAL_ENDPOINT" \
      --data-urlencode "subject=$uri" \
      --write-out $'\n%{http_code}'); then
    http_status="${response##*$'\n'}"
    response_body="${response%$'\n'*}"
    if [[ "$http_status" == "201" ]]; then
      scheduled=$((scheduled + 1))
      log "$prefix SCHEDULED http=$http_status $uri"
    else
      failed=$((failed + 1))
      log "$prefix FAILED http=$http_status $uri"
      if [[ -n "$response_body" ]]; then
        log "  Response: ${response_body:0:500}"
      fi
    fi
  else
    curl_status=$?
    failed=$((failed + 1))
    log "$prefix FAILED curl_exit=$curl_status $uri"
  fi
done

# 5. Summary: HTTP 201 means scheduled, not finished; verify logs/graph later.
if [[ "$MODE" == "dry-run" ]]; then
  log "SUMMARY mode=dry-run total=$index would_heal=$index failed=0"
  log "No requests sent. Re-run with --execute and HEAL_ENDPOINT to heal."
else
  log "SUMMARY mode=execute total=$index scheduled=$scheduled failed=$failed"
  log "Verify dispatcher logs and Oost-Vlaanderen's graph; scheduling is not completion."
fi
log "Finished (UTC): $(date -u +%Y-%m-%dT%H:%M:%SZ)"

if [[ "$failed" -gt 0 ]]; then
  exit 1
fi
