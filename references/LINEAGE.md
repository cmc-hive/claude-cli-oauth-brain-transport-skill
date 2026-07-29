# LINEAGE — Python Precursor → Rust Transport

The pattern was proven twice, in two languages, a year apart. The deltas
between the two implementations are the curriculum: everything the Rust port
added is something the Python version's simplicity was silently paying for.

## Generation 1 — `claude_extract.py` (Python, batch pipeline)

A meeting-ingest pipeline needed a structured-extraction pass over thousands
of transcripts (summary, decisions, action items, entities, quotes, topics)
on a 30-minute cron. Metered API pricing × a corpus that size made cost the
design constraint; the fix was `claude -p` on the subscription.

Shape:

```python
env = {k: v for k, v in os.environ.items()
       if k not in {"ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "CLAUDE_API_KEY"}}
proc = subprocess.run(
    [claude_bin, "-p", "--model", model, "--output-format", "json",
     "--no-session-persistence"],
    input=prompt, capture_output=True, text=True, timeout=180, env=env)
envelope = json.loads(proc.stdout)
if envelope.get("subtype") != "success": return None
data = json.loads(_strip_fences(envelope["result"]))
```

What it established (all still canon):

| Decision | Detail |
|----------|--------|
| Key-strip set | The exact three vars: `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN`, `CLAUDE_API_KEY` |
| OAuth fallback | With keys stripped, the CLI uses stored OAuth creds (macOS keychain service `"Claude Code-credentials"`) |
| Flag set | `-p --model … --output-format json --no-session-persistence`, prompt on stdin |
| Envelope gate | `subtype == "success"` before touching `result` |
| Fence strip | ` ```json ` wrapper removed before parse |
| Schema-in-prompt | Whole target schema embedded in the system prompt with "no commentary, no fences" rules |
| Anti-hallucination rule | "If the transcript is too short or unclear, return mostly empty arrays — never invent content" |
| Model economics | Mid-tier model for extraction; the big model "is overkill and chews more subscription quota" |
| Metered fallback | `USE_API=1` env flag → Anthropic SDK with `ANTHROPIC_API_KEY`, same interface |

What it could get away with (batch cron, humans downstream): returning `None`
on every failure, no retry, no typed errors, no token accounting, 180s
timeout, sequential I/O (transcripts were small enough).

## Generation 2 — `claude_cli.rs` (Rust, async service transport)

A daemon needed the same economics but as a first-class **transport**: a
`ClaudeCliGenerator` implementing the same `MessageGenerator` trait as the
metered HTTP client — a drop-in, selected by env flag. The decision was
recorded in the architecture doc as: *brain calls go through the CLI on the
subscription (the licensed CLI/Agent SDK surface), ~$0 marginal; structured
extraction via JSON-schema prompt + validate/retry; metered generator
retained behind a transport env flag; never put a subscription OAuth token
on the raw HTTP API path.*

What the port added, and why:

| Addition | Forced by |
|----------|-----------|
| Concurrent stdin writer task | Large prompts deadlocked the sequential write-then-read against a filling stdout pipe |
| 300s timeout + `kill_on_drop` | Big-model adaptive thinking holds non-streaming calls open for minutes; orphans leak quota |
| Typed error taxonomy (spawn / timeout / failed / envelope / result / malformed-structured) | A service must route on failure class; `None` routes on nothing |
| Retry policy as code: 1 retry, malformed-JSON only | Batch could shrug; a service that retried transport errors would burn quota and mask faults |
| `CLAUDE_CONFIG_DIR` → isolated profile dir | The daemon must not share the human's interactive login; profile-per-service (CAAM-style vault dirs) |
| Structured suffix as a constant appended to the user prompt | Portable across call sites; system prompt stays job-specific |
| Parse-gate guarantee | Callers receive text that is *known-valid JSON*; shape is their contract |
| Shadow-price accounting | Real tokens logged, `billed_usd=0.0`, metered-equivalent estimate alongside — budgets bind, subsidy visible |
| Char-boundary-safe truncation for stderr/detail | Multi-byte chars straddling a byte cut panicked in logs |
| Envelope struct with `#[serde(default)]` + unknown-field tolerance | The envelope grows fields over time; strict parsing would rot |
| Live smoke tests, `#[ignore]`-gated, key vars removed | Acceptance evidence that OAuth (not a leaked key) answered; skipped when the profile is absent |

## The Portable Core

If you implement this in a third language, the invariant set is:

1. Spawn `claude -p --model M --output-format json --no-session-persistence`, prompt on stdin.
2. Strip the three key vars; set `CLAUDE_CONFIG_DIR` to the service profile.
3. Concurrent stdin write; killing timeout.
4. Gate on exit code AND `subtype`/`is_error`.
5. Structured = directive + pretty schema in prompt → strip one fence → parse → retry once on malformed only.
6. Log tokens with $0 billed + shadow cost.
7. Metered HTTP client behind an env flag, same interface.

Everything else is idiom.
