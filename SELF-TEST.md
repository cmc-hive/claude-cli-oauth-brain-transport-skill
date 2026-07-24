# Self-Test: claude-cli-oauth-brain-transport

## Purpose
Validate structure, links, script contracts, toolchain, and the load-bearing
claims (key-strip set, flag set, structured directive) that would silently
rot if the CLI or the skill drifted.

## Quick Validation

```bash
cd ~/.claude/skills/claude-cli-oauth-brain-transport

# Structure
for f in SKILL.md SELF-TEST.md README.md LICENSE config.env.example \
         scripts/README.md scripts/doctor.sh scripts/oauth-call.sh scripts/structured-extract.sh \
         references/TRANSPORT-SPEC.md references/STRUCTURED-OUTPUT.md \
         references/LINEAGE.md references/CAVEATS-AND-TOS.md; do
  [ -f "$f" ] || { echo "MISSING: $f"; exit 1; }
done

# Frontmatter
head -1 SKILL.md | grep -q '^---$' || { echo "BAD FRONTMATTER"; exit 1; }
grep -q '^name: claude-cli-oauth-brain-transport$' SKILL.md || { echo "BAD NAME"; exit 1; }

# Links resolve
grep -o '](references/[A-Z-]*\.md)' SKILL.md | sed 's/](//;s/)//' | sort -u | \
  while read -r f; do [ -f "$f" ] || { echo "BROKEN LINK: $f"; exit 1; }; done || exit 1

# Scripts executable + syntax-clean
for s in scripts/*.sh; do
  [ -x "$s" ] || { echo "NOT EXECUTABLE: $s"; exit 1; }
  bash -n "$s" || { echo "SYNTAX ERROR: $s"; exit 1; }
done

# Load-bearing claims stay true
grep -q 'ANTHROPIC_AUTH_TOKEN' SKILL.md scripts/oauth-call.sh || { echo "KEY-STRIP SET DRIFTED"; exit 1; }
grep -q -- '--no-session-persistence' scripts/oauth-call.sh || { echo "FLAG SET DRIFTED"; exit 1; }
grep -q 'Respond with ONLY a single JSON value' scripts/structured-extract.sh || { echo "DIRECTIVE DRIFTED"; exit 1; }
grep -q 'Respond with ONLY a single JSON value' SKILL.md || { echo "DIRECTIVE MISSING FROM SKILL"; exit 1; }
grep -qi 'never put a subscription' SKILL.md || { echo "HARD RULE MISSING"; exit 1; }

# Retry policy stated where it's implemented
grep -q 'NEVER retry' scripts/structured-extract.sh || { echo "RETRY POLICY DRIFTED"; exit 1; }

# Toolchain
command -v jq >/dev/null || echo "WARN: jq missing (scripts require it)"
command -v claude >/dev/null || echo "WARN: claude CLI missing (transport requires it)"

# Doctor runs offline-clean (no live call)
scripts/doctor.sh >/dev/null || echo "WARN: doctor reports BROKEN — inspect scripts/doctor.sh output"

echo "claude-cli-oauth-brain-transport self-test: PASS"
```

## Live Proof (optional — spends one small subscription call)

```bash
cd ~/.claude/skills/claude-cli-oauth-brain-transport
scripts/doctor.sh --live          # must print: live OAuth call answered PONG
```

## Semantic Spot-Checks (eyes, not grep)

- The `claude -p --output-format json` envelope still matches
  TRANSPORT-SPEC.md after a CLI upgrade (run one call, eyeball the fields).
- `--json-schema` in print mode: re-test occasionally; if it becomes
  reliable, STRUCTURED-OUTPUT.md's premise changes and the skill needs a rev.
- Model names in examples (`claude-sonnet-4-6`) are still current tiers.
- CAVEATS-AND-TOS.md posture still matches the vendor's published terms for
  subscription/CLI programmatic use.
