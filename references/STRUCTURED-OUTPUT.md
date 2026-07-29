# STRUCTURED-OUTPUT — Schema-in-Prompt + Validate/Retry

The single most-relearned lesson of this pattern. Written down so nobody
relearns it again.

## The Failure You Will Hit

The CLI's schema flag (`--json-schema`) does **not** reliably constrain the
agentic print loop. It frequently answers conversationally — prose around
the JSON, a markdown fence, a helpful preamble — and your pipeline dies at
`JSON.parse`. Structured-output config that works on the raw Messages API
is simply **not on the CLI print-mode surface** in a trustworthy form.

## The Pattern That Works

Shape the prompt; validate the result yourself. Four steps:

### 1. Append the directive + schema to the prompt

After the volatile instruction, append **verbatim**:

```
Respond with ONLY a single JSON value that conforms to this JSON Schema. Output no prose, no explanation, and no markdown code fences — just the raw JSON:
```

…then the **pretty-printed** JSON Schema. Pretty-printing matters: the model
follows an indented schema more faithfully than a minified one.

Schema tips that raise compliance:
- `"required"` on every field you'll read — the model treats optional as optional.
- `"additionalProperties": false` on objects.
- Enums for closed sets (`"sentiment": {"enum": ["positive","neutral","negative","mixed"]}`).
- Inline the expected shape in the system prompt too when the call is
  single-purpose (the Python precursor put the whole schema in the system
  prompt as a worked example — belt and braces).

### 2. Strip fences

The model sometimes wraps output in ` ```json … ``` ` anyway. Strip exactly
one leading/trailing fence pair (with optional language tag), then trim:

```python
def _strip_fences(s: str) -> str:
    s = s.strip()
    if s.startswith("```"):
        s = re.sub(r"^```(?:json)?\s*", "", s)
        s = re.sub(r"\s*```$", "", s)
    return s.strip()
```

Edge case the Rust port hardened: a bare "```json" with no body must yield
`""` (a parse failure), not a panic.

### 3. Parse-gate

Parse the stripped text as JSON. The transport's guarantee to callers is
**"the text is valid JSON"** — schema-shape validation (right fields, right
types) belongs to the caller, who knows the domain. Don't build a JSON-Schema
validator into the transport; the parse gate catches the actual failure mode
(prose/fences), and shape errors are prompt bugs you fix at the source.

### 4. Retry — with the strict policy

```
for attempt in 1..=(1 + structured_retries):    # 1 retry is the proven default
    envelope = run_once(model, prompt)           # transport error? → RAISE. No retry.
    text = strip_fences(envelope.result)
    if parses_as_json(text): return text
    log warn(attempt, …); continue               # malformed? → retry
raise MalformedStructured(attempts, last_parse_error)
```

| Failure | Action | Rationale |
|---------|--------|-----------|
| Malformed JSON after fence-strip | retry (once) | The model was chatty; a re-roll usually lands |
| Spawn / timeout / non-zero exit / bad envelope / `subtype != success` | **fail, never retry** | Infrastructure fault; retrying burns subscription quota, hides the fault, and hammers rate limits |
| Valid JSON, wrong shape | return it | Caller's contract; fix the schema/prompt, not the transport |

## Plain (Unstructured) Calls

No schema → no directive, no fence-strip, no retry. Return `result` as-is.
One attempt, period.

## Testing the Structured Path

- **Unit**: prompt assembly (directive present iff schema present; instruction
  precedes schema), fence-stripping table (` ```json `, bare ` ``` `,
  no-fence, fence-without-body), envelope parsing against a captured real
  envelope.
- **Live smoke** (opt-in only — it spends subscription quota): a small schema
  (`{"summary": string, "decisions": [string]}` with `required` +
  `additionalProperties: false`) over a two-line transcript, asserting the
  response parses and carries both fields, **with all API-key env vars
  removed** so the test proves the OAuth path answered. Gate it behind
  `#[ignore]`/a flag and skip when the profile dir is absent.
