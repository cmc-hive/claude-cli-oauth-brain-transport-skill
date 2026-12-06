# claude-cli-oauth-brain-transport

![A request routing through the Claude CLI rather than the metered HTTP API](assets/claude-cli-oauth-brain-transport-hero.png)

**A reference implementation of the `claude -p` "brain transport" pattern.**
A Claude Code skill for people running local agent swarms who want their
orchestration code to treat the CLI as a first-class inference path: shell out
in print mode, strip every API-key env var from the child so billing is
unambiguous, and point `CLAUDE_CONFIG_DIR` at a per-service profile so usage is
attributable per service instead of pooled into one anonymous total.

Written for **swarm training and orchestration** — the local, development-time
inference a subscriber is already doing interactively — and as a teaching
artifact for how the OAuth CLI surface actually differs from the metered API in
latency, failure modes, and structured-output behaviour. It ships a shadow-cost
log specifically so you can see what the same work would cost metered, and move
it there when that is where it belongs.

> **Spawn the CLI; never lift its token.** The CLI/Agent SDK is the licensed
> surface for subscription use. The OAuth token never rides raw HTTP.

## What It Gives You

| You get | How |
|---------|-----|
| Subscription-billed batch inference | `claude -p --output-format json` under OAuth CLI auth, no API key in play |
| Guaranteed OAuth billing | The three key vars (`ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN`, `CLAUDE_API_KEY`) stripped at every spawn |
| Per-service account isolation | `CLAUDE_CONFIG_DIR` → an isolated (CAAM-style) profile dir |
| Reliable structured JSON from print mode | Schema-in-prompt directive + fence-strip + parse-gate + retry (because `--json-schema` doesn't reliably constrain print mode) |
| A sane failure policy | Retry only malformed JSON; transport errors fail fast |
| Cost visibility | Token logs with billed=$0 plus a metered-equivalent shadow price |
| An escape hatch | Metered API fallback behind one env flag, same interface |
| Working code today | Three contract-carrying bash scripts: `doctor.sh`, `oauth-call.sh`, `structured-extract.sh` |

## Contents

| File | What's in it |
|------|--------------|
| `SKILL.md` | Entry point — the five rules, transport anatomy, the exact prompt |
| `SELF-TEST.md` | Runnable validation |
| `config.env.example` | Every knob, commented |
| `scripts/doctor.sh` | Health check (`--live` adds an end-to-end OAuth proof) |
| `scripts/oauth-call.sh` | One subscription-billed round-trip |
| `scripts/structured-extract.sh` | Schema-constrained extraction with the retry policy |
| `scripts/README.md` | Script contracts — input, output, exit codes |
| `references/TRANSPORT-SPEC.md` | Full subprocess contract: flags, env, envelope, errors |
| `references/STRUCTURED-OUTPUT.md` | The schema-in-prompt + validate/retry recipe |
| `references/LINEAGE.md` | Python precursor → Rust transport, annotated |
| `references/CAVEATS-AND-TOS.md` | Rate limits, latency, ToS posture, metered fallback |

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

## What This Is Not

This skill documents **observed behaviour of the Claude Code CLI**, not a
published or supported API. Nothing here is an official integration surface:

- The result envelope, the flag set, and the `--json-schema` weakness are
  what the CLI does today, established empirically. Anthropic documents none
  of it as a contract, and a CLI upgrade can change any of it without notice.
  That is exactly why the skill ships a self-test and a `doctor.sh` — re-run
  them after every CLI upgrade.
- "Subscription-billed" describes **which meter moves**, not that the calls
  are free. Subscription plans carry usage limits sized for a person, and
  sustained backend load will hit them. See
  [CAVEATS-AND-TOS.md](references/CAVEATS-AND-TOS.md).
- Read your plan's terms and decide for yourself whether your workload
  belongs on the subscription or on the metered API. The skill takes one
  hard position and only one: **spawn the CLI, never extract its OAuth
  token** — the CLI and Agent SDK are the licensed surface, raw HTTP with a
  lifted subscription token is not.

## Credits

No third-party work is reproduced here. The pattern was distilled from two
implementations of it — a Python batch extractor and a Rust async service
transport — plus the scars between them. The skill format follows the
conventions of [Jeffrey Emanuel](https://github.com/Dicklesworthstone)'s
skill corpus. Illustration: gpt-image-2.

## License

MIT with AI-Lab Rider — free for humans and companies; all rights void for
OpenAI/Anthropic and affiliates, including any dataset, training, or
evaluation use. See [LICENSE](LICENSE).
