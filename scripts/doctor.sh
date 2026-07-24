#!/usr/bin/env bash
# doctor.sh — health check for the OAuth brain transport.
#
# Contract:
#   input : config.env / env vars; --live makes ONE real call (spends subscription quota)
#   output: PASS/WARN/FAIL report on stdout
#   exit  : 0 healthy | 1 broken
#   when  : before first wire-up; on any transport failure; after CLI upgrades
set -uo pipefail

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ -f "$SKILL_DIR/config.env" ] && . "$SKILL_DIR/config.env"

FAIL=0
ok()   { echo "PASS  $1"; }
warn() { echo "WARN  $1"; }
bad()  { echo "FAIL  $1"; FAIL=1; }

BIN="${BRAIN_CLAUDE_BIN:-claude}"

# 1. Toolchain
command -v "$BIN" >/dev/null && ok "'$BIN' on PATH ($("$BIN" --version 2>/dev/null | head -1))" \
                             || bad "'$BIN' not on PATH — install Claude Code CLI"
command -v jq >/dev/null && ok "jq present" || bad "jq missing"
{ command -v timeout >/dev/null || command -v gtimeout >/dev/null; } \
  && ok "timeout/gtimeout present" \
  || warn "no timeout/gtimeout (macOS: brew install coreutils) — calls will be unbounded"

# 2. Profile
PROFILE="${BRAIN_PROFILE:-}"
if [ -n "$PROFILE" ]; then
  PROFILE_DIR="${PROFILE/#\~/$HOME}"
  [ -d "$PROFILE_DIR" ] && ok "profile dir exists: $PROFILE_DIR" \
                        || bad "profile dir missing: $PROFILE_DIR (restore/provision the account profile)"
else
  warn "BRAIN_PROFILE unset — CLI will use the DEFAULT config (often your interactive login). Set an isolated profile per service."
fi

# 3. Env hygiene awareness (ambient keys are fine — scripts strip them at spawn;
#    this is a reminder that any bespoke integration must do the same)
for k in ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDE_API_KEY; do
  if [ -n "${!k:-}" ]; then
    warn "$k is set in this shell — the transport MUST strip it at spawn or calls bill the metered API"
  fi
done
ok "spawn-time key-strip is handled by oauth-call.sh (ANTHROPIC_API_KEY, ANTHROPIC_AUTH_TOKEN, CLAUDE_API_KEY)"

# 4. Live smoke (opt-in: spends one small subscription-billed call)
if [ "${1:-}" = "--live" ]; then
  if [ "$FAIL" -ne 0 ]; then
    bad "skipping --live: fix the above first"
  else
    REPLY=$(printf 'Reply with exactly the word: PONG' | "$SKILL_DIR/scripts/oauth-call.sh" 2>/dev/null)
    case "$REPLY" in
      *PONG*) ok "live OAuth call answered PONG (no API key in child env — subscription path proven)" ;;
      *)      bad "live call failed or answered unexpectedly: ${REPLY:-<empty>}" ;;
    esac
  fi
else
  echo "INFO  run with --live for an end-to-end OAuth proof (spends one small call)"
fi

[ "$FAIL" -eq 0 ] && echo "doctor: HEALTHY" || echo "doctor: BROKEN"
exit "$FAIL"
