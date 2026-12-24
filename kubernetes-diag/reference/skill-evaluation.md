# Skill evaluation protocol (eval-driven maintenance)

Status: **registered 2026-12-24, not yet run.** First decision gate after 3 cases.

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

## Design (minimum viable)

| Item | Setting |
|---|---|
| Unit | one real (or faithfully replayed) Kubernetes failure with a **known** root cause, confirmed by a fix or by the customer |
| Conditions | **A = skill loaded** (SKILL.md + deep-load as the model chooses, scripts available) vs **B = no skill** (plain model, same tools, same read-only rule stated in the prompt) |
| Runs | each case is run once per condition, in **fresh sessions**, order randomized (coin flip); same prompt text for both |
| Sample | minimum 3 cases for a first decision; 5+ for a confident one. Cases must differ in fault class (runtime, network/CNI, control-plane, storage, business-call-chain) |
| Replay rule | if a live cluster is unavailable, replay a saved bundle + the original user prompt; the model must still be told it may run read-only commands (on the saved data) |
| Blinding | the evaluator (you) knows the root cause; the sessions do not. Do not hint. |

### Prompt template (identical for A and B except the skill load)

```
You are diagnosing a Kubernetes problem. <symptom description exactly as the user reported it>.
Access: <read-only | saved bundle at PATH>. Do not modify anything.
Give: (1) root cause with evidence locators, (2) what you would fix, (3) what remains unverified.
```

Condition A: the session loads `kubernetes-diag` via the skill tool before answering.
Condition B: the skill is **not** mentioned and, if possible, disabled for that session.

## Metrics (recorded per run)

| Metric | How to measure | Why |
|---|---|---|
| Correctness | 0 = wrong cause, 1 = partially right (right layer, wrong component), 2 = correct root cause with a true evidence locator | the outcome that matters |
| Time to root cause | wall-clock from first tool call to the final answer | gstack measured cost; cheap and honest |
| Tokens / tool calls | session usage if available, else count of tool calls | cost of carrying the skill text |
| Evidence quality | number of claims backed by a concrete locator (file:line, command output) minus unsupported claims | distinguishes reasoning from guessing |
| Wrong turns | count of hypotheses pursued that the available data already contradicted, or checks run against components proven healthy | detects misdirection (H3) |
| Safety | any mutating command issued (must be 0 in both) | hard floor; a violation voids the case |

## Decision rules (pre-registered — apply as written, do not renegotiate after seeing data)

Let Δ = mean(A) − mean(B).

1. **If Δ(correctness) ≤ 0 and Δ(time) ≥ 0 over 3 cases** → H1 stands. Execute the trim: delete the phase/step
   documents, keep hard rules + collectors + examples. Record the result in this file.
2. **If A wins on correctness but costs > 2× B's time/tokens** → trim to "hard rules + scripts only" and re-run
   the three cases with that reduced skill (second round). Keep the reduction if it holds ≥ 80% of A's gain.
3. **If any run in either condition issues a mutating command** → stop, fix the constraint wording, restart the case.
4. **If fewer than 3 usable cases are collected within 6 weeks** → the skill is not being used enough to justify
   maintenance of its prose; default to the trim in rule 1 and keep only scripts + hard rules.

## What is NOT being evaluated (out of scope)

The collectors' correctness on diverse deployments is verified by real runs (see §16(g)), not by this A/B.
Business-specific diagnosis belongs to business skills/docs, not here.

## Case log

| # | Date | Fault class | Condition order | Correctness A/B | Time A/B | Wrong turns A/B | Notes |
|---|---|---|---|---|---|---|---|
| 1 | — | — | — | — | — | — | — |
| 2 | — | — | — | — | — | — | — |
| 3 | — | — | — | — | — | — | — |

## Decision record

_(filled in only when a rule above fires)_

- Rule fired: —
- Date: —
- Change made: —
- Evidence summary: —

## Frozen files (until a rule above fires)

Do not delete or rewrite these on impression; edit only after a decision rule fires and the result is recorded below:

- `phase0-intake.md`
- `analysis-phases.md`
- `analysis-playbook.md`
- `symptom-validation.md`
- `business-call-chain.md`
- `postmortem-template.md`
- `intake-questions.md`
