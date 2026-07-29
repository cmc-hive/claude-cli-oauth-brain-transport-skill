#!/usr/bin/env bash
# structured-extract.sh — schema-constrained extraction via schema-in-prompt + validate/retry.
#
# Contract:
#   input : prompt on stdin; -s <schema.json> (required); -m <model>; -r <retries> (default 1)
#   output: validated raw JSON on stdout (guaranteed to parse); diagnostics on stderr
#   exit  : 0 success | 1 transport error (never retried) | 2 malformed JSON after retries
#   when  : structured extraction from shell; golden-testing extraction prompts
#
# Policy (the load-bearing part): retry ONLY on malformed JSON. Transport
# errors from oauth-call.sh propagate immediately — retrying them burns
# subscription quota and hides infrastructure faults.
set -euo pipefail

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCHEMA="" MODEL_ARGS=() RETRIES=1
while getopts "s:m:r:" opt; do
  case "$opt" in
    s) SCHEMA="$OPTARG" ;;
    m) MODEL_ARGS=(-m "$OPTARG") ;;
    r) RETRIES="$OPTARG" ;;
    *) echo "usage: structured-extract.sh -s schema.json [-m model] [-r retries] < prompt.txt" >&2; exit 1 ;;
  esac
done
[ -n "$SCHEMA" ] && [ -f "$SCHEMA" ] || { echo "ERROR: -s schema.json required" >&2; exit 1; }
command -v jq >/dev/null || { echo "ERROR: jq required" >&2; exit 1; }
jq empty "$SCHEMA" || { echo "ERROR: schema is not valid JSON" >&2; exit 1; }

# Assemble once: instruction + strict-JSON directive + pretty-printed schema.
# (--json-schema does NOT reliably constrain print mode; the prompt does.)
PROMPT="$(cat)"
DIRECTIVE="Respond with ONLY a single JSON value that conforms to this JSON Schema. Output no prose, no explanation, and no markdown code fences — just the raw JSON:"
FULL_PROMPT="$PROMPT

$DIRECTIVE
$(jq . "$SCHEMA")"

strip_fences() {  # remove one leading/trailing ``` / ```json fence pair
  sed -e '1s/^```[a-zA-Z]*[[:space:]]*$//' -e '$s/^```[[:space:]]*$//' | \
    awk 'NF || found {found=1; lines[++n]=$0} END{while(n && lines[n]=="") n--; for(i=1;i<=n;i++) print lines[i]}'
}

ATTEMPTS=$((1 + RETRIES))
for attempt in $(seq 1 "$ATTEMPTS"); do
  set +e
  RAW=$(printf '%s' "$FULL_PROMPT" | "$SKILL_DIR/scripts/oauth-call.sh" ${MODEL_ARGS[@]+"${MODEL_ARGS[@]}"})
  CODE=$?
  set -e
  [ "$CODE" -eq 0 ] || exit 1   # transport error: fail fast, NEVER retry

  CANDIDATE=$(printf '%s\n' "$RAW" | strip_fences)
  if printf '%s' "$CANDIDATE" | jq empty 2>/dev/null; then
    printf '%s\n' "$CANDIDATE"
    exit 0
  fi
  echo "WARN: attempt $attempt/$ATTEMPTS — output did not parse as JSON; retrying" >&2
done

echo "ERROR: malformed structured output after $ATTEMPTS attempt(s)" >&2
exit 2
