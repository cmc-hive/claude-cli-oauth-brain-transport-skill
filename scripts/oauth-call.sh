#!/usr/bin/env bash
# oauth-call.sh — one subscription-billed `claude -p` round-trip.
#
# Contract:
#   input : prompt on stdin; -m <model> (default: claude-sonnet-4-6)
#   output: result text on stdout; diagnostics on stderr
#   exit  : 0 success | 1 transport (spawn/exit/timeout) | 2 bad envelope/non-success
#   when  : ad-hoc calls, smoke tests, shell pipelines
set -euo pipefail

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ -f "$SKILL_DIR/config.env" ] && . "$SKILL_DIR/config.env"

MODEL="${BRAIN_MODEL:-claude-sonnet-4-6}"
while getopts "m:" opt; do
  case "$opt" in
    m) MODEL="$OPTARG" ;;
    *) echo "usage: oauth-call.sh [-m model] < prompt.txt" >&2; exit 1 ;;
  esac
done

BIN="${BRAIN_CLAUDE_BIN:-claude}"
PROFILE="${BRAIN_PROFILE:-}"
TIMEOUT_S="${BRAIN_TIMEOUT:-300}"

command -v "$BIN" >/dev/null || { echo "ERROR: '$BIN' not on PATH" >&2; exit 1; }
command -v jq >/dev/null     || { echo "ERROR: jq required" >&2; exit 1; }

# Profile selection: CLAUDE_CONFIG_DIR → isolated (CAAM-style) profile dir.
declare -a ENVSET=()
if [ -n "$PROFILE" ]; then
  PROFILE_DIR="${PROFILE/#\~/$HOME}"
  [ -d "$PROFILE_DIR" ] || { echo "ERROR: profile dir missing: $PROFILE_DIR" >&2; exit 1; }
  ENVSET+=("CLAUDE_CONFIG_DIR=$PROFILE_DIR")
fi

# Wall-clock ceiling that kills the child. macOS: `brew install coreutils`.
TIMEOUT_CMD=""
command -v timeout  >/dev/null && TIMEOUT_CMD="timeout"
command -v gtimeout >/dev/null && TIMEOUT_CMD="gtimeout"
[ -n "$TIMEOUT_CMD" ] || echo "WARN: no timeout/gtimeout — call is unbounded" >&2

# Env hygiene: strip every metered-key var so the CLI falls back to OAuth.
# Never put a subscription token on the raw HTTP path — we only spawn the CLI.
set +e
OUT=$(env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN -u CLAUDE_API_KEY \
      ${ENVSET[@]+"${ENVSET[@]}"} \
      ${TIMEOUT_CMD:+"$TIMEOUT_CMD" "$TIMEOUT_S"} "$BIN" -p --model "$MODEL" \
        --output-format json --no-session-persistence 2>/tmp/oauth-call-stderr.$$)
CODE=$?
set -e

if [ "$CODE" -ne 0 ]; then
  echo "ERROR: claude exited $CODE (124=timeout). stderr:" >&2
  head -c 800 /tmp/oauth-call-stderr.$$ >&2 || true; echo >&2
  rm -f /tmp/oauth-call-stderr.$$
  exit 1
fi
rm -f /tmp/oauth-call-stderr.$$

# Envelope gate: exit 0 does NOT imply success — check subtype/is_error.
# NB: jq's `//` treats false as absent, so test booleans with ==, never `// default`.
if ! jq -e '.subtype == "success" and .is_error == false' <<<"$OUT" >/dev/null 2>&1; then
  SUBTYPE=$(jq -r '.subtype? // "unparseable"' <<<"$OUT" 2>/dev/null || echo unparseable)
  IS_ERR=$(jq -r '.is_error? | tostring' <<<"$OUT" 2>/dev/null || echo "?")
  echo "ERROR: non-success envelope (subtype=$SUBTYPE is_error=$IS_ERR)" >&2
  jq -r '.result // empty' <<<"$OUT" 2>/dev/null | head -c 400 >&2 || true; echo >&2
  exit 2
fi

# Shadow accounting: billed $0; log real tokens for visibility.
jq -r '"tokens in=\(.usage.input_tokens) out=\(.usage.output_tokens) cache_read=\(.usage.cache_read_input_tokens // 0) billed_usd=0.0 (subscription)"' \
  <<<"$OUT" >&2 || true

jq -r '.result' <<<"$OUT"
