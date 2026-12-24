# Skill evaluation protocol (eval-driven maintenance)

Status: **registered 2026-12-24, not yet run.** First decision gate after 3 cases.

Amended 2026-12-24 **before any case was run** (pre-data amendment, after review): Rule 1 now distinguishes
"full skill has no gain" from H1 and uses a second round; added the 3-case fragility guard; replay leakage rule;
same-model / true-disable requirement for condition B; blind scoring; Rule 4 recorded as "no evidence" not H1.

This skill has never been evaluated against a no-skill baseline. Per the gstack principle a skill is a
 perishable asset: keep it only while measured benefit exceeds its cost (context tokens, time, misdirection).
This file pre-registers the method so that the keep/trim/delete decision is made on data, not impressions.

## Hypotheses under test

- **H1 (no-gain):** for current models, the phase/step documents (`phase0-intake`, `analysis-phases`,
  `analysis-playbook`, `symptom-validation`, `business-call-chain`, `postmortem-template`) add no measurable
  quality benefit — the model reasons the same way without them. Supported indirectly by one observation:
  in a real session (2026-12-22 CNPG backup case) the model never followed the phase skeleton yet reached a
  correct, evidence-backed root cause.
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
| 1 | — | — | — | — | — | — | — | — | — | — | — | — |
| 2 | — | — | — | — | — | — | — | — | — | — | — | — |
| 3 | — | — | — | — | — | — | — | — | — | — | — | — |

## Decision record

_(filled in only when a rule above fires)_

- Rule fired: —
- Date: —
- Change made: —
- Evidence summary: —

## Frozen files (until a rule above fires)

The freeze is declared **here only** — the frozen documents themselves and `SKILL.md` carry no in-file
freeze markers, so the frozen text stays byte-identical to baseline commit `98d5b3d`. Verify with:

```
git diff 98d5b3d -- kubernetes-diag/reference/{phase0-intake,analysis-phases,analysis-playbook,symptom-validation,business-call-chain,postmortem-template,intake-questions}.md
```

An empty diff means the freeze held. Do not delete or rewrite these on impression; edit only after a
decision rule above fires and the result is recorded in the Decision record:

- `phase0-intake.md`
- `analysis-phases.md`
- `analysis-playbook.md`
- `symptom-validation.md`
- `business-call-chain.md`
- `postmortem-template.md`
- `intake-questions.md`
