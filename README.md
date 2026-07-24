# claude-cli-oauth-brain-transport

![claude-cli-oauth-brain-transport hero](assets/claude-cli-oauth-brain-transport-hero.png)

**Subscription-billed Claude inference for backend services.** A Claude Code
skill that teaches the `claude -p` "brain transport" pattern: shell out to
the CLI in print mode, strip every API-key env var from the child, point
`CLAUDE_CONFIG_DIR` at a per-service account profile — and your pipeline's
analysis and extraction calls bill against a Claude.ai subscription at ~$0
marginal instead of metered API credits.

> **Spawn the CLI; never lift its token.** The CLI/Agent SDK is the licensed
> surface for subscription use. The OAuth token never rides raw HTTP.

## What It Gives You

| You get | How |
|---------|-----|
| ~$0-marginal batch inference | `claude -p --output-format json` under subscription auth |
| Guaranteed OAuth billing | The three key vars (`ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN`, `CLAUDE_API_KEY`) stripped at every spawn |
| Per-service account isolation | `CLAUDE_CONFIG_DIR` → an isolated (CAAM-style) profile dir |
| Reliable structured JSON from print mode | Schema-in-prompt directive + fence-strip + parse-gate + retry (because `--json-schema` doesn't reliably constrain print mode) |
| A sane failure policy | Retry only malformed JSON; transport errors fail fast |
| Cost visibility | Token logs with billed=$0 plus a metered-equivalent shadow price |
| An escape hatch | Metered API fallback behind one env flag, same interface |
| Working code today | Three contract-carrying bash scripts: `doctor.sh`, `oauth-call.sh`, `structured-extract.sh` |

## Contents

```
claude-cli-oauth-brain-transport/
├── SKILL.md                       entry point — rules, anatomy, exact prompt
├── SELF-TEST.md                   runnable validation
├── config.env.example             every knob, commented
├── scripts/
│   ├── doctor.sh                  health check (+ --live OAuth proof)
│   ├── oauth-call.sh              one subscription-billed round-trip
│   ├── structured-extract.sh      schema-constrained extraction w/ retry policy
│   └── README.md                  script contracts
└── references/
    ├── TRANSPORT-SPEC.md          full subprocess contract: flags, env, envelope, errors
    ├── STRUCTURED-OUTPUT.md       the schema-in-prompt + validate/retry recipe
    ├── LINEAGE.md                 Python precursor → Rust transport, annotated
    └── CAVEATS-AND-TOS.md         rate limits, latency, ToS posture, fallback
```

## Install

```bash
git clone https://github.com/justakeyboardbetweenus/claude-cli-oauth-brain-transport-skill \
  ~/.claude/skills/claude-cli-oauth-brain-transport
cd ~/.claude/skills/claude-cli-oauth-brain-transport
cp config.env.example config.env    # edit: profile, model, timeout
scripts/doctor.sh --live            # end-to-end OAuth proof
```

Requires: the Claude Code CLI (logged in), `jq`, and `timeout`/`gtimeout`
(macOS: `brew install coreutils`).

## Quick Taste

```bash
echo "Summarize: the meeting moved launch to Friday." | scripts/oauth-call.sh
# → summary text; stderr shows: tokens in=… out=… billed_usd=0.0 (subscription)

echo "Extract summary + decisions: We ship Friday. Alex owns the SLA doc." \
  | scripts/structured-extract.sh -s schema.json | jq .
# → raw JSON, guaranteed parseable — no prose, no fences
```

## Summary

| Aspect | Position |
|--------|----------|
| Billing | Claude.ai subscription (usage limits), not metered credits |
| Surface | `claude -p` / Agent SDK — the licensed one; raw HTTP with the OAuth token is a hard never |
| Best for | Batch analysis, extraction sweeps, briefs, enrichment (5–120s/call invisible) |
| Not for | Streaming, live tickers, chat UX — those stay on the metered API |
| Structured output | Prompt-shaped and self-validated; never trust `--json-schema` in print mode |
| Scale posture | Dedicated account for heavy/fleet automation; shadow-cost log tells you when to go metered |

## Credits

Distilled from two production implementations of the pattern — a Python
batch extractor and a Rust async service transport — plus the scars between
them. Skill format follows the
[skill-craft](https://github.com/justakeyboardbetweenus) house method,
grounded in Jeffrey Emanuel's skill-corpus conventions.

MIT License (with AI-Lab Rider) — see [LICENSE](LICENSE).
