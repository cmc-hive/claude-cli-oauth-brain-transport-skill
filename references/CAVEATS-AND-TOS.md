# CAVEATS-AND-TOS — Limits, Latency, Posture, Fallback

The pattern is legitimate and cheap; it is not free of physics or policy.
Know these before betting a production path on it.

## ToS Posture (the part that protects your account)

| Posture | Status |
|---------|--------|
| Shelling out to the `claude` CLI / Agent SDK under your subscription | The **licensed surface**. This is what the CLI is for |
| Extracting the OAuth token and calling the HTTP API with it | **Off the licensed surface.** Never do this — not "risky", *never* |
| Moderate backend automation on the account you also use interactively | Supported surface, but subscription plans are sized for interactive use — keep volumes proportionate |
| A fleet of always-on agents from datacenter IPs on your **primary** account | Trips abuse detection. Proven foot-gun in fleet deployments |

Rules of engagement:

1. **The token never rides raw HTTP.** Your code never reads, parses, logs,
   or forwards the credential. The CLI owns it end to end.
2. **Dedicated account for heavy automation.** A service hammering all day —
   and *especially* anything running from cloud/datacenter IPs across many
   parallel agents — gets its own subscription account in its own profile
   dir, never your primary. Your interactive account is not fleet fuel.
3. **Volume honesty.** Subscription limits are sized for a person, not a
   service. If a workload only pencils out against those limits, it belongs
   on the metered API — that is what metering is for. The shadow-cost log
   (TRANSPORT-SPEC.md) reports what the same work would cost metered, so the
   decision is made against a real number rather than a hunch.

## Rate-Limit Behavior Under Load

- Subscription auth trades metered credits for **usage limits** (rolling
  windows per account/plan). Under sustained backend load you will hit them,
  and the CLI surfaces it as a non-success envelope / error — which this
  transport correctly treats as **fatal, not retryable**. Blind retry loops
  make the lockout worse.
- Design for it: bounded concurrency (start serial; this is a batch
  transport, not a firehose), spacing on cron-style sweeps, and the metered
  fallback flag as the pressure valve.
- Multiple services sharing one profile share one limit pool. Profile-per-
  service (via `CLAUDE_CONFIG_DIR`) at least makes attribution honest;
  separate accounts make it real isolation.

## Latency vs the API

Expect **seconds of overhead** per call versus the raw Messages API:
process spawn, CLI bootstrap, and the agentic wrapper around your prompt —
before model time. Plus:

- **No streaming.** `-p` is one-shot; you get the full result or nothing.
  Live tickers, chat UIs, token-by-token UX stay on the metered API.
- Big-model calls with adaptive thinking can legitimately run **minutes**;
  that's why the timeout ceiling is ~300s, not 30.
- Cache-heavy call shapes (stable context before volatile instruction) still
  pay off — the `usage` block reports cache reads/writes just like the API.

Right-fit jobs: post-hoc analysis, extraction sweeps, brief generation,
enrichment — anything where 5–120s per call is invisible.

## The Metered Fallback (keep it wired, keep it dark)

Retain the plain HTTP client behind an env flag (`BRAIN_TRANSPORT=api` /
`USE_API=1` style), implementing the **same interface** so callers never
know which transport answered. Flip it when:

- subscription limits start biting a deadline-bearing workload,
- you need streaming or an API-only feature (server-side structured outputs,
  batches),
- the volume-honesty test above says "pay for it",
- or the CLI itself is broken/unavailable on a host.

Because the interface is shared and the flag is env-level, the flip is an
ops action, not a code change — which is the whole point of building this
as a transport rather than a script.

## Environment Gotchas

| Gotcha | Detail |
|--------|--------|
| Ambient keys re-enter | Wrappers, CI, dotfiles, and `direnv` love exporting `ANTHROPIC_API_KEY`. Strip at **spawn time**, every spawn — not once at service start |
| Wrong profile silently answers | If `CLAUDE_CONFIG_DIR` is unset the CLI uses the default config — often your interactive login. Doctor-check the dir exists before first use |
| Headless hosts have no keychain | On Linux/CI the credential lives in the profile dir; provision it (e.g. restore a CAAM-style profile backup), don't try to script a browser login |
| CLI upgrades move cheese | Flags and envelope fields evolve. The envelope tolerates unknown fields by design; re-run your live smoke after CLI upgrades |
| Session bleed | Forgetting `--no-session-persistence` fills the profile with junk sessions and can leak context between unrelated calls |
