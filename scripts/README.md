# Scripts Inventory

Run directly, not copy-pasted. All read `../config.env` (copy from
`config.env.example`) if present; environment variables override it.

| Script | Input | Output | Exit Code | Run When |
|--------|-------|--------|-----------|----------|
| `doctor.sh [--live]` | config/env; `--live` spends one small subscription call | PASS/WARN/FAIL report | 0 healthy, 1 broken | Before first wire-up; on any transport failure; after CLI upgrades |
| `oauth-call.sh [-m model]` | prompt on **stdin** | result text on stdout; token log on stderr | 0 ok, 1 transport, 2 bad envelope | Ad-hoc subscription-billed calls; smoke tests; shell pipelines |
| `structured-extract.sh -s schema.json [-m model] [-r retries]` | prompt on **stdin**; JSON Schema file | guaranteed-parseable JSON on stdout | 0 ok, 1 transport (never retried), 2 malformed after retries | Structured extraction; golden-testing extraction prompts |

Examples:

```bash
# Health check, then prove the OAuth path end-to-end
scripts/doctor.sh --live

# Plain call
echo "Summarize: the meeting moved launch to Friday." | scripts/oauth-call.sh

# Structured extraction
cat > /tmp/schema.json <<'EOF'
{"type":"object",
 "properties":{"summary":{"type":"string"},
               "decisions":{"type":"array","items":{"type":"string"}}},
 "required":["summary","decisions"],"additionalProperties":false}
EOF
echo "Extract summary and decisions: We decided to ship Friday. Alex owns the SLA doc." \
  | scripts/structured-extract.sh -s /tmp/schema.json | jq .
```

These scripts are a **reference implementation** of the transport contract
(see `../references/TRANSPORT-SPEC.md`), suitable for pipelines and tests.
For a long-running service, implement the same contract natively in your
language (worked examples in `../references/LINEAGE.md`) — a spawn-per-call
shell script is fine for cron sweeps, not for a hot loop.
