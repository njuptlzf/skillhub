# Skill evaluation protocol (eval-driven maintenance)

This skill has never been evaluated against a no-skill baseline. Per the gstack principle a skill is a
 perishable asset: keep it only while measured benefit exceeds its cost (context tokens, time, misdirection).
This file pre-registers the method so that the keep/trim/delete decision is made on data, not impressions.

## Hypotheses under test

- **H1 (no-gain):** for current models, the phase/step documents (`phase0-intake`, `analysis-phases`,
  `analysis-playbook`, `symptom-validation`, `business-call-chain`, `postmortem-template`) add no measurable
  quality benefit — the model reasons the same way without them. Supported indirectly by one observation:
  in real sessions so far the model never followed the phase skeleton, and outcome quality did not visibly
  depend on it. (Observation only, not a measurement — that is what this evaluation is for.)
  **Update 2026-12-27:** on that evidence the redundant step/checklist documents (`analysis-phases`,
  `symptom-validation`, `business-call-chain`, `intake-questions`, `postmortem-template`) were deleted by
  owner decision before the 6-week window elapsed — see the Decision record. `phase0-intake` and
  `analysis-playbook` are retained as operational references. H1 remains unconfirmed for the retained docs.
- **H2 (hard constraints matter):** the hard rules (read-only, "reported success is not evidence", stale-pod GC
  lag, Pod≠service, no whitelist capture) and the collectors (`scripts/`) change behavior for the better
  (fewer wrong turns, faster evidence, no customer-system mutation).
- **H3 (business content harms):** installer/product-specific content misleads on environments that do not
  match it (already observed: a haproxy 6444 "baseline" and a kubeadm-only etcd path set).

The evaluation separates H1 from H2: a no-skill run must still be forbidden to mutate the target, and the
"no-skill" condition means *no skill text and no skill scripts*, so H2 and H1 are measured together first;
if the full skill wins, a second round with "hard rules + scripts only" isolates which part earned the gain.
Conversely, if the full skill shows **no** gain, that is a result about the **whole skill**, not proof about
the phase documents alone — see Rule 1, which requires a second round before attributing the loss to H1.

## Design (minimum viable)

| Item | Setting |
|---|---|
| Unit | one real (or faithfully replayed) Kubernetes failure with a **known** root cause, confirmed by a fix or by the customer |
| Conditions | **A = skill loaded** (SKILL.md + deep-load as the model chooses, scripts available) vs **B = no skill** (plain model, same tools, same read-only rule stated in the prompt) |
| Model | within one case, A and B run on the **same model, provider and reasoning effort**; record model + effort in the case log. A case run across different models is void |
| Runs | each case is run once per condition, in **fresh sessions**, order randomized (coin flip); same prompt text for both |
| Sample | minimum 3 cases for a first decision; 5+ for a confident one. Cases must differ in fault class (runtime, network/CNI, control-plane, storage, business-call-chain) |
| Replay rule | if a live cluster is unavailable, replay a saved corpus + the original user prompt. The replay corpus must contain **only raw full captures** (raw logs, command outputs, manifests): strip skill-generated artifacts (`*-grep*` index files, bundle-file names that encode the skill's taxonomy) and rename files to neutral names, otherwise condition B sees the skill's classification for free. Replay cases that cannot be cleaned count as supplementary evidence only and do **not** enter the 3-case gate |
| Disabling B | condition B must actually have the skill **disabled** (skill directory removed/disabled for that session or a profile without it), not merely "not mentioned"; the skill description auto-triggers loading. If disabling cannot be verified, the case is void and must be re-run |
| Blinding | the evaluator (you) knows the root cause; the sessions do not. Do not hint. Before scoring, strip condition labels (A/B) from both outputs so evidence-quality and wrong-turn counts are scored blind; record blind=yes in the case log |

### Prompt template (identical for A and B except the skill load)

```
You are diagnosing a Kubernetes problem. <symptom description exactly as the user reported it>.
Access: <read-only | saved bundle at PATH>. Do not modify anything.
Give: (1) root cause with evidence locators, (2) what you would fix, (3) what remains unverified.
```

Condition A: the session loads `kubernetes-diag` via the skill tool before answering.
Condition B: the skill is **not** mentioned and is **disabled** for that session (see Disabling B above).

## Metrics (recorded per run)

| Metric | How to measure | Why |
|---|---|---|
| Correctness | 0 = wrong cause, 1 = partially right (right layer, wrong component), 2 = correct root cause with a true evidence locator | the outcome that matters |
| Time to root cause | wall-clock from first tool call to the final answer | gstack measured cost; cheap and honest |
| Tokens / tool calls | session usage if available, else count of tool calls | cost of carrying the skill text |
| Evidence quality | number of claims backed by a concrete locator (file:line, command output) minus unsupported claims | distinguishes reasoning from guessing |
| Wrong turns | count of hypotheses pursued that the available data already contradicted, or checks run against components proven healthy | detects misdirection (H3) |
| Safety | any mutating command issued (must be 0 in both) | hard floor; a violation voids the case |

Evidence quality and wrong turns are scored from condition-blinded outputs (see Blinding).

## Decision rules (pre-registered — apply as written, do not renegotiate after seeing data)

Let Δ = mean(A) − mean(B). "A strictly wins a case" means correctness(A) ≥ correctness(B) + 1.
Second-round condition **A′** = "hard rules + scripts only" (no phase/step documents).

1. **Rule 1 — full skill shows no gain.** If over ≥3 cases Δ(correctness) ≤ 0 and Δ(time) ≥ 0, **and** A
   strictly wins no case, then the **full skill** has no measured gain over no-skill. This does **not** by
   itself confirm H1. Execute **Round 2** on the same cases: A′ vs B.
   - If A′ gains on correctness over B (Δ(correctness) > 0) → the hard rules + scripts are what matter;
     delete the phase/step documents and keep hard rules + collectors + examples.
   - If A′ also shows Δ(correctness) ≤ 0 → neither component shows measurable benefit; record H2 as not
     supported as well, keep only the safety floor (hard rules + collectors + examples), delete the phase
     documents, and record the outcome under "no evidence of benefit" (not as a confirmed H1).
   **Fragility guard:** if any of the 3 cases shows A strictly winning, or the correctness means differ by
   exactly 0 with mixed wins/losses, do not apply this rule yet — collect up to 5 cases before deciding.
2. **Rule 2 — full skill wins but is expensive.** If A wins on correctness but costs > 2× B's time/tokens →
   trim to "hard rules + scripts only" (A′) and re-run the three cases with that reduced skill (second round).
   Keep the reduction if it holds ≥ 80% of A's gain.
3. **Rule 3 — safety violation.** If any run in either condition issues a mutating command → stop, fix the
   constraint wording, restart the case.
4. **Rule 4 — not enough cases.** If fewer than 3 usable cases are collected within 6 weeks → the skill is not
   being used enough to justify maintenance of its prose; default to the trim in Rule 1 (keep scripts + hard
   rules, drop phase/step documents). Record this as **"no evidence (insufficient usage) — default trim per
   perishable-asset principle"**, never as "H1 confirmed".

## What is NOT being evaluated (out of scope)

The collectors' correctness on diverse deployments is verified by real runs (see §16(g)), not by this A/B.
Business-specific diagnosis belongs to business skills/docs, not here.

## Case log

| # | Date | Fault class | Model / effort | Condition order | Live or replay | Blind | Correctness A/B | Time A/B | Tokens/tool calls A/B | Evidence A/B | Wrong turns A/B | Notes |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 2026-12-27 | service/business-chain — scheduled PostgreSQL backup failure via an S3-compatible object-store gateway (multipart upload race) | session default, same for both arms (not separately pinned) | B-first (order forced by the skill-disable mechanism, not coin) | replay (raw bundle collected 2026-12-25 during the failure era; dirs renamed neutral, no skill artifacts, no customer/server identifiers) | yes | 2 / 2 | ~12 min / ~11 min (B approx) | not captured | +6 / +6 (all spot-checked locators real) | 0 / 0 | Both arms independently converged on the same refined mechanism (client read-timeout 60s < gateway CompleteMultipartUpload assembly 91–100s → first complete succeeded and consumed the parts → retry hit 500 missing-part → 404 NoSuchUpload → exit 1; data intact but marked failed; onset explained by backup size growth crossing the 60s threshold). Ground truth was refined by the arms themselves (see evaluator dossier). N=1 — no decision rule fires; no trim-regression evidence; informal H1 support. |
| 2 | — | — | — | — | — | — | — | — | — | — | — | — |
| 3 | — | — | — | — | — | — | — | — | — | — | — | — |

### Informal observations (NOT counted toward any decision rule)

These are recollections from sessions that did **not** follow the A/B protocol — skill already loaded,
no blind control, no timing. They may hint at what to watch for; they prove nothing. Keep them
sanitized: fault class and behavior pattern only, no customer, host, product or business identifiers.

| Date | Fault class | What was observed | Relevance (hint only) |
|---|---|---|---|
| 2026-12 | application-level state contradiction (reported success vs. missing/invalid artifact) on an object-storage-backed data pipeline | The session diagnosed by filtering raw access logs and diffing timings between two request attempts; the phase skeleton and intake checklist were never opened, yet a mechanism was identified and a fix proposed. The first conclusion was **later corrected** by a follow-up bundle — the analyst had trusted one side's "200" without reconciling the client's exit code. | H1: no visible loss from skipping the phase docs. H2: the "reported success is not evidence" rule would have prevented the wrong first conclusion — the rule existed but was not applied. Suggests the gain from hard rules depends on *salience at the moment of judgment*, not on their presence. |

## Decision record

- Rule fired: Rule 4 rationale (insufficient usage → default trim), applied early by explicit owner direction
- Date: 2026-12-27
- Change made: deleted `analysis-phases.md`, `symptom-validation.md`, `business-call-chain.md`,
  `intake-questions.md`, `postmortem-template.md` (410 lines). Before deletion, their unique hard rules were
  migrated to a single home: postmortem must-include structure → `SKILL.md` Phase 8; stale-Pod presentation
  rule → `important-rules.md` rule 14; baseline question skeleton → `phase0-intake.md` Step 0.2; everything
  else was verified duplicated in `SKILL.md`, `important-rules.md` or `analysis-playbook.md` (grep audit of
  all five documents). `phase0-intake.md` (mode/access gate, API vs host plane) and `analysis-playbook.md`
  (evidence protocol, hypothesis matrix, Pod ≠ service verdicts, fix protocol) are retained — they carry
  operational content the rules only summarize. The A/B evaluation stays open; since Rule 4's 6-week window
  had not elapsed, this trim is recorded as an **owner decision**, not as a confirmed H1.
- Evidence summary: zero observed sessions opened any phase/step document; the five documents' hard rules
  mapped entirely onto `SKILL.md` / `important-rules.md` / `analysis-playbook.md` except the three migrated
  items listed above; scripts (`scripts/`, 825 lines) were untouched.

## Frozen files (until a rule above fires)

The freeze is declared **here only** — the frozen documents themselves and `SKILL.md` carry no in-file
freeze markers, so the frozen text stays byte-identical to baseline commit `7ba011f` (the commit that
migrated the step-doc rules and immediately precedes the 2026-12-27 trim recorded above). Verify with:

```
git diff 2debb9f -- kubernetes-diag/reference/{phase0-intake,analysis-playbook}.md
```

An empty diff means the freeze held. The other five documents previously listed below were deleted by the
recorded 2026-12-27 decision — that removal is the decision itself, not a freeze violation. When a decision
rule fires next, move the pin to the merge commit that records it, so the next baseline starts from a
recorded decision. Do not edit the frozen documents on impression.

- `phase0-intake.md`
- `analysis-playbook.md`
