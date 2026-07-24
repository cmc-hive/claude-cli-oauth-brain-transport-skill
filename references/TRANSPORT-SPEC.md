# TRANSPORT-SPEC — The Subprocess Contract

Everything a correct implementation must do, in one place. Both proven
implementations (Python precursor, Rust transport) honor every row.

## Invocation

```
claude -p --model <model> --output-format json --no-session-persistence
```

| Element | Rule |
|---------|------|
| Binary | Resolve `claude` from `PATH`; allow an env override (e.g. `BRAIN_CLAUDE_BIN`) for pinned installs |
| `-p` | Print mode: one-shot, non-interactive. There is **no streaming** on this surface |
| `--model` | Explicit, per call. Tier your presets: big model for heavy analysis, small model for fast/cheap loops |
| `--output-format json` | Gives the machine-readable result envelope (below) |
| `--no-session-persistence` | Backend calls must not pollute session history or leak state between calls |
| Prompt | **stdin only.** Transcripts and context bundles blow past argv limits |

## Child Environment

| Var | Action | Why |
|-----|--------|-----|
| `ANTHROPIC_API_KEY` | **remove** | Present → CLI bills the metered API |
| `ANTHROPIC_AUTH_TOKEN` | **remove** | Alias; same failure |
| `CLAUDE_API_KEY` | **remove** | Alias; same failure |
| `CLAUDE_CONFIG_DIR` | **set** to the service's profile dir | Selects the account (isolated profile, e.g. a CAAM-managed `~/.claude-accounts/<profile>`). Unset → the CLI's default config + OS credential store (macOS keychain service `"Claude Code-credentials"`) |
| Everything else | inherit | The CLI needs `HOME`, `PATH`, locale, etc. |

With the keys stripped, the CLI falls back to its stored OAuth credentials —
that fallback **is** the mechanism. The token itself is never read, parsed,
or forwarded by your code.

## Prompt Assembly Order

```
<system prompt>            # the CLI's own agentic system prompt wraps this; that's fine
\n\n---\n\n
<stable context bundle>    # cacheable, changes rarely (docs, transcript, account state)
\n\n
<volatile instruction>     # the actual ask
[\n\n<strict-JSON directive + pretty-printed schema>]   # structured calls only
```

Skip empty sections cleanly (no orphan separators). Keeping stable context
before the volatile instruction maximizes prompt-cache hits across calls.

## Concurrency + Timeout

- **Write stdin from a separate task/thread** while awaiting stdout. A large
  prompt + sequential write-then-read deadlocks: the child fills its stdout
  pipe before you've finished writing its stdin.
- Broken pipe on the stdin write is **not** fatal by itself — the exit status
  and envelope carry the real diagnosis.
- **Timeout ~300s**, and the timeout must **kill the child** (`kill_on_drop`,
  `subprocess.run(timeout=…)`, etc.). Big models with adaptive thinking hold
  a non-streaming call open for minutes on a meaty brief; orphaned children
  leak quota.

## Result Envelope

```json
{
  "type": "result", "subtype": "success", "is_error": false,
  "result": "<the text you want>",
  "session_id": "abc-123", "stop_reason": "end_turn",
  "api_error_status": null,
  "total_cost_usd": 0.0146894,
  "usage": {"input_tokens": 9, "cache_creation_input_tokens": 6053,
            "cache_read_input_tokens": 17704, "output_tokens": 46,
            "service_tier": "standard"}
}
```

| Check | Rule |
|-------|------|
| Process exit | Non-zero → transport error with truncated stderr. **Zero does not imply success** |
| Envelope parse | stdout must parse as JSON → else transport error |
| `subtype == "success"` and `is_error == false` | Both required; else transport error carrying `subtype`, `is_error`, `api_error_status`, and a truncated `result` as detail |
| Unknown fields | Ignore (timings, `modelUsage`, `total_cost_usd`, …) — the envelope grows over time |
| `usage` | Field names match the Messages API `usage` block; map it straight onto your token accounting |
| `session_id` | Use as the response id; default to a sentinel when empty |
| `is_error` gotcha (jq/JS) | `is_error` is a **boolean false** on success. jq's `//` and JS `||` treat `false` as absent — `.is_error // true` reads success as failure (hit live during this skill's dogfooding). Test with `==`, never with a default-operator |

## Error Taxonomy (typed, minimum viable)

| Error | Trigger | Retry? |
|-------|---------|--------|
| `CliSpawn` | binary missing / spawn or wait failure | no |
| `CliTimeout` | wall clock exceeded (child killed) | no |
| `CliFailed` | non-zero exit; carry code + stderr (truncate ~800 chars, char-boundary-safe) | no |
| `CliEnvelope` | stdout not parseable as the envelope | no |
| `CliResult` | `subtype != "success"` or `is_error` | no |
| `CliMalformedStructured` | structured text not valid JSON after all attempts | this IS the retried case — see STRUCTURED-OUTPUT.md |

The whole policy in one line: **only malformed structured JSON retries;
everything else fails fast.**

## Accounting

Log every call with:

- real token counts from `usage` (budgets bind on tokens, not dollars),
- `billed_usd = 0.0` (subscription path),
- a **shadow cost**: the metered-equivalent estimate from your price table.

The shadow price keeps the subsidy visible and tells you exactly when a
workload has outgrown the subscription and should flip to the metered
fallback (see CAVEATS-AND-TOS.md).
