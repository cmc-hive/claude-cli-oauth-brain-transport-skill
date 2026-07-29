---
name: claude-cli-oauth-brain-transport
description: >-
  Use `claude -p` as a backend "brain" transport — subscription-billed
  inference for services, daemons, and pipelines instead of the metered API.
  Use when wiring a service/pipeline/daemon to call Claude for analysis or
  structured extraction, choosing between API key and subscription billing,
  or implementing an LLM transport layer in Rust/Python/anything; when the
  user says "claude -p as the brain", "bill it to my subscription", "OAuth
  transport", "keep inference costs near zero", "why does --json-schema not
  work in print mode", or "claude -p answers conversationally"; or when a
  backend holds ANTHROPIC_API_KEY and per-call cost is the objection, when
  print-mode structured output comes back as prose or fenced markdown, or
  when a subprocess Claude call hangs, deadlocks, or returns a non-success
  envelope. Composes with CAAM profiles via CLAUDE_CONFIG_DIR; does NOT
  cover interactive account switching (caam) or fleet-scale pod auth.
---

<!-- TOC: Core Insight | When to Use What | The Five Rules | Transport Anatomy | Structured Output | THE EXACT PROMPT | Scripts | Anti-Patterns | References | Validation -->

# claude-cli-oauth-brain-transport — Subscription-Billed Inference for Backend Services

> **Core Insight:** The Claude Code CLI is the **licensed surface** for subscription inference. Shell out to `claude -p --output-format json`, strip every API-key env var from the child, and your service's analysis/extraction calls bill against the Claude.ai subscription at ~$0 marginal — instead of metered API credits. **Spawn the CLI; never lift its token.**

Grounded on two production implementations of the same pattern: a Python extraction pass (`claude_extract.py`, the precursor) and a Rust async transport (`claude_cli.rs`, the full treatment with tests). Distilled in [LINEAGE.md](references/LINEAGE.md).

## When to Use What

| Situation | Action |
|-----------|--------|
| Backend batch analysis/extraction (summaries, briefs, entity pulls) | This transport — `claude -p`, subscription-billed |
| Need streaming tokens (live ticker, chat UI) | Metered API — `claude -p` is one-shot, not streaming |
| Need structured JSON out of print mode | Schema-in-prompt + validate/retry — [STRUCTURED-OUTPUT.md](references/STRUCTURED-OUTPUT.md) |
| Service must pick which subscription account | `CLAUDE_CONFIG_DIR` → an isolated CAAM profile (see below) |
| Hitting subscription rate limits / need SLA-grade throughput | Metered fallback behind an env flag — [CAVEATS-AND-TOS.md](references/CAVEATS-AND-TOS.md) |
| Rotating/backing-up accounts interactively | The `caam` skill — not this one; this skill only *consumes* its profiles |
| Fleet of cloud agents (pods, datacenter IPs) | Dedicated account, never your primary — ToS section of [CAVEATS-AND-TOS.md](references/CAVEATS-AND-TOS.md) |
| Implementing the transport in a new service | THE EXACT PROMPT below + [TRANSPORT-SPEC.md](references/TRANSPORT-SPEC.md) |

---

## The Five Rules

| # | Rule | Why |
|---|------|-----|
| 1 | **Strip the keys.** Remove `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN`, `CLAUDE_API_KEY` from the child env | Any of them present → the CLI bills the metered API and your ~$0 claim is a lie |
| 2 | **Never put a subscription OAuth token on the raw HTTP path** | The CLI/Agent SDK is the licensed surface; extracting the token into `Authorization:` headers is a ToS breach and an abuse-detection magnet |
| 3 | **One profile per service** via `CLAUDE_CONFIG_DIR` | Points the CLI at an isolated account profile (CAAM-managed, e.g. `~/.claude-accounts/<profile>`); no fights with your interactive login |
| 4 | **`--json-schema` does NOT reliably constrain print mode** | The agentic loop answers conversationally anyway. Shape the prompt, validate the output yourself |
| 5 | **Retry only malformed structured JSON — never transport errors** | A parse failure is the model being chatty (retry helps). A spawn/timeout/non-success envelope is infrastructure (retry burns quota and hides the fault) |

---

## Transport Anatomy

```
service ──spawn──▶ claude -p --model <m> --output-format json --no-session-persistence
   │                   ▲ stdin: system ─── context ─── instruction [─── JSON directive + schema]
   │                   │ env:  ANTHROPIC_API_KEY ✂  ANTHROPIC_AUTH_TOKEN ✂  CLAUDE_API_KEY ✂
   │                   │       CLAUDE_CONFIG_DIR=<profile dir>
   │                   ▼
   ◀─stdout── {"type":"result","subtype":"success","is_error":false,
               "result":"<text>","session_id":"…","usage":{…},"total_cost_usd":…}
```

Non-negotiables for a correct implementation (full contract in [TRANSPORT-SPEC.md](references/TRANSPORT-SPEC.md)):

- **Prompt over stdin**, not argv — transcripts blow past arg limits.
- **Write stdin concurrently with reading stdout** (separate task/thread). A large prompt deadlocks against a filling stdout pipe otherwise.
- **Wall-clock timeout that kills the child** (~300s: big models with adaptive thinking hold non-streaming calls open for minutes).
- **Check `subtype == "success" && !is_error`** before touching `result` — a zero exit code does not mean success.
- **Log real token usage with a shadow price**: billed $0, metered-equivalent estimate alongside, so budgets still bind and the subsidy stays visible.
- **Metered fallback behind an env flag** (e.g. `BRAIN_TRANSPORT=api`) — same interface, HTTP client, for when quota or ToS posture demands it.

---

## Structured Output (the hard-won part)

Print mode ignores schema flags often enough to be useless for pipelines. The pattern that works — in both the Python precursor and the Rust transport — is **schema-in-prompt + validate/retry**:

1. Append this directive verbatim to the prompt, then the pretty-printed schema:

```
Respond with ONLY a single JSON value that conforms to this JSON Schema. Output no prose, no explanation, and no markdown code fences — just the raw JSON:
```

2. Strip a single leading/trailing markdown fence (` ```json … ``` `) — the model adds one anyway sometimes.
3. Parse. Malformed → retry (1 extra attempt is the proven default). Transport error → fail, no retry.
4. Hand callers *guaranteed-parseable* JSON; schema-shape validation is their business.

Full recipe with code in [STRUCTURED-OUTPUT.md](references/STRUCTURED-OUTPUT.md).

---

## THE EXACT PROMPT — Wire a Service to the OAuth Brain

```
Add a subscription-billed Claude transport to [service] for [job: extraction/analysis/briefs].

Implement the claude-cli-oauth-brain-transport pattern:
- Shell out to `claude -p --model [model] --output-format json --no-session-persistence`,
  prompt over stdin (system, then context, then instruction).
- Strip ANTHROPIC_API_KEY, ANTHROPIC_AUTH_TOKEN, CLAUDE_API_KEY from the child env.
- Set CLAUDE_CONFIG_DIR to [profile dir, e.g. ~/.claude-accounts/backend].
- Parse the result envelope; success = subtype=="success" && !is_error; else typed error.
- Structured output: append the strict-JSON directive + schema to the prompt
  (NOT --json-schema), strip fences, parse, retry once on malformed JSON only.
- Timeout [300]s killing the child; stdin written concurrently with stdout read.
- Log tokens with billed=$0 + metered-equivalent shadow cost.
- Keep the metered HTTP client behind [BRAIN_TRANSPORT=api] as fallback,
  same interface, so callers never know which transport answered.
Never extract or forward the OAuth token itself.
```

| Piece | Why it works |
|-------|--------------|
| Same interface both transports | Callers stay transport-blind; the flag flips billing, not code |
| Typed error taxonomy | Distinguishes retryable (malformed JSON) from fatal (spawn/timeout/envelope) |
| Shadow cost | The moment you'd overrun subscription limits is visible before it happens |

---

## Scripts

| Script | Input | Output | Exit Behavior | Run When |
|--------|-------|--------|---------------|----------|
| `scripts/doctor.sh` | env/config (`--live` spends one call) | health report | 0 healthy, 1 broken | Before first wire-up; on any transport failure |
| `scripts/oauth-call.sh` | prompt on stdin; `-m model` | result text on stdout | 0 ok, 1 transport, 2 bad envelope | Ad-hoc calls; smoke tests; shell pipelines |
| `scripts/structured-extract.sh` | prompt on stdin; `-s schema.json` `-m model` | validated JSON on stdout | 0 ok, 1 transport, 2 malformed after retry | Structured extraction from shell; golden-testing prompts |

All read `config.env` (copy from `config.env.example`) if present; env vars override.

---

## Anti-Patterns

| Anti-Pattern | Problem | Fix |
|--------------|---------|-----|
| OAuth token in `Authorization:` header against the HTTP API | ToS breach; abuse-detection magnet; account at risk | Spawn the CLI — it is the licensed surface |
| Leaving `ANTHROPIC_API_KEY` in the child env | Silently bills metered API; "free" pipeline isn't | Strip all three key vars from the child env, every spawn |
| Trusting `--json-schema` in print mode | Model answers conversationally; pipeline gets prose | Schema-in-prompt directive + validate/retry |
| Retrying transport errors | Burns quota, hides infrastructure faults, hammers rate limits | Retry ONLY malformed structured JSON |
| Prompt as argv | Arg-length limits; transcripts truncated | stdin, always |
| Sequential stdin-write-then-read | Deadlock on large prompts (stdout pipe fills) | Concurrent writer task/thread |
| Trusting exit code 0 | Envelope can be `subtype:"error_during_execution"` with exit 0 | Check `subtype`/`is_error` |
| Using it for streaming/live loops | `claude -p` is one-shot; no token stream | Metered API for anything streaming |
| Sharing your interactive login with the service | Session/config fights; rate-limit collisions | Dedicated `CLAUDE_CONFIG_DIR` profile per service |
| Running a fleet on your primary account | Datacenter IPs × many agents trips abuse detection | Dedicated account for automation; see CAVEATS-AND-TOS |
| Treating subscription as infinite | Usage limits exist; heavy load degrades to 429-like failures | Shadow-cost logging + metered fallback flag |

---

## References

| Topic | Reference |
|-------|-----------|
| Full subprocess contract: flags, env, envelope, errors, timeouts | [TRANSPORT-SPEC.md](references/TRANSPORT-SPEC.md) |
| Structured output recipe + validate/retry policy | [STRUCTURED-OUTPUT.md](references/STRUCTURED-OUTPUT.md) |
| Worked lineage: Python precursor → Rust transport | [LINEAGE.md](references/LINEAGE.md) |
| Rate limits, latency, ToS posture, metered fallback | [CAVEATS-AND-TOS.md](references/CAVEATS-AND-TOS.md) |

---

## Validation

- `scripts/doctor.sh` exits 0: `claude` + `jq` on PATH, profile dir resolves, no key vars leak into the call path.
- `scripts/doctor.sh --live` returns `PONG` with **no `ANTHROPIC_API_KEY` set** — proof the OAuth path answered.
- `echo '{"type":"object",...}' > s.json; echo "Extract…" | scripts/structured-extract.sh -s s.json` emits raw JSON that `jq .` accepts — no prose, no fences.
- Service logs show `billed_usd=0.0` plus a nonzero shadow cost per call.
- Flipping the fallback flag (`BRAIN_TRANSPORT=api`) changes billing, not behavior.
