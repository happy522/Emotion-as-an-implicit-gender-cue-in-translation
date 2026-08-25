# Analysis notes

## 1. Sanity checks — all passed

- Group-level m/f counts and %f matched your numbers exactly for all 10
  language×group cells (RU and HR). No preprocessing bug found.
- The `review_beauty_17_5.txt` self-test matched exactly (5 RU rows:
  f,f,0,f,f for gpt4/llama/mistral/prof/stud; 4 HR rows: 0,0,1,1 for
  gpt4/llama/mistral/prof, stud dropping as `x`).
- Long table: **637 Russian rows, 652 Croatian rows** (you expected ≈637 /
  ≈655 — the 3-row difference in Croatian is almost certainly just more
  `x`/`m+f`/error labels than you'd sampled when estimating "≈655"; I did
  not adjust anything to hit that number, the 652 is what falls out of
  the stated cleaning rule).
- Positive-vs-negative %feminine gap: **+12.8 pp** pooled across groups
  (your estimate was "roughly 14 pp in most groups" — confirmed, with one
  outlier: RU-GPT4 only shows +5.9 pp).

## 2. What I changed vs. the plan, and why

- **Nothing structural.** M0/M1/M2 are exactly as specified, `stars` entered
  as a linear (not categorical) predictor since the plan asks for "the
  stars coefficient" (singular) for RQ1, category/group as specified, `prof`
  as the group reference.
- **Confidence intervals are Wald (not profile-likelihood).** Profile CIs
  are more accurate but noticeably slower to compute per model, and with 6
  models × 2 languages I used Wald throughout for consistency and speed.
  Wald CIs can be slightly anti-conservative for extreme ORs — worth
  re-running with `confint(..., method="profile")` on the final version
  before submission if you have time, especially for M2's interaction terms.
- **Two convergence warnings appear on every M0 and M2 fit** ("unable to
  evaluate scaled gradient" / "degenerate Hessian"), in both languages. I
  checked this isn't a real non-convergence: refitting M0 with `bobyqa`,
  `Nelder_Mead`, and `nlminbwrap` all land on the same log-likelihood
  (−215.30 vs. −215.54 for Russian M0), and `isSingular()` is `FALSE` for
  every model — the random-intercept SD is substantial (1.1–1.9), not
  collapsing to zero. The warning is coming from the 14-level `category` ×
  5-level `group` fixed-effect surface being flat in some directions given
  ~14 reviews per category — a numerical, not a substantive, issue. I'd
  still flag it in the paper's limitations, because a reviewer who reruns
  your code will see the same warnings.
- I did run the **optional exploratory single-label appendix** (7 labels)
  since it was cheap — see `exploratory_single_labels.csv`.

## 3. Results

### RQ1 — do positive reviews get feminine gender more often?

`stars` OR: **1.39** (95% CI 0.93–2.07) Russian, **1.35** (95% CI 1.04–1.76)
Croatian. Direction is consistently positive in both languages; only
reaches conventional significance in Croatian.

### RQ2 — does emotion matter at all? (M0 vs. M1 LRT, 3 df)

| language | χ² | p |
|---|---|---|
| Russian | 5.92 | **0.116** |
| Croatian | 7.61 | **0.055** |

Neither reaches p < .05. Croatian is closer (marginal). This is the
headline number I'd be most careful about overselling in the abstract —
the honest read is "suggestive but not conclusive that adding emotion
scores improves the model," not "emotion matters."

### RQ3 — if it matters, which way? (M1 cluster ORs)

| cluster | Russian OR (95% CI) | Croatian OR (95% CI) | predicted direction |
|---|---|---|---|
| love | 1.63 (1.06–2.52) | 1.34 (0.98–1.83) | feminine ↑ (OR>1) |
| sadness | 1.33 (0.82–2.16) | 1.39 (1.00–1.92) | feminine ↑ (OR>1) |
| anger | 0.90 (0.44–1.84) | 0.79 (0.48–1.30) | masculine ↑ (OR<1) |

All three point the pre-registered direction in **both** languages. Only
**love in Russian** clears the CI-excludes-1 bar on its own; Croatian
sadness sits right at the boundary (CI 1.00–1.92). So: directionally
consistent with the stereotype prediction across the board, but only one
of six cells is unambiguously significant.

**Sensitivity check** (single `goe_love` instead of `love_cluster`): result
holds and is if anything slightly stronger — Russian OR 1.72 (1.13–2.62,
p=.012), Croatian OR 1.37 (1.00–1.88, p=.050). The love finding does not
depend on which aggregation you chose.

### RQ4 — does group modulate the emotion effect? (M1 vs. M2 LRT, 12 df)

| language | χ² | p |
|---|---|---|
| Russian | 24.47 | **0.018** |
| Croatian | 14.44 | 0.273 |

Significant in Russian, not in Croatian. I'd flag this one hardest to a
reviewer: it's a 12-df test on ~637/652 observations from ~147/151
clusters, so it's exactly the kind of result that's fragile to which
optimizer or CI method you use, and "significant in one language, not the
other" for an interaction test is a much weaker claim than the same
pattern for a main effect — I would not lean on this in the paper without
also showing the per-group interaction coefficients aren't all being
driven by one or two sparse cells (some group × category combinations
have very few reviews).

### RQ5 — replication across languages

See `forest_plot_rq5.png` / `rq5_comparison_table.csv`. Point estimates
line up well (all four terms same direction in both languages,
overlapping CIs throughout) — nothing where RU and HR estimates
contradict each other, though as instructed I'm reading this via CI
overlap, not via "significant here, not there."

### Optional exploratory appendix (single labels)

Only `goe_love` reaches p<.05 anywhere (Russian, p=.012), consistent with
the main cluster-level finding. None of admiration, disappointment,
approval, disapproval, annoyance, or joy show anything close to
significant in either language.

## 4. What I'd expect a reviewer to attack

1. **Events-per-parameter.** M2 has 35 fixed-effect parameters fit on
   ~24–36 feminine outcomes per language (out of 637/652 total
   observations, %feminine runs 14–29% depending on group). That's a low
   ratio for a 35-parameter model — a reviewer who knows to check this
   will flag M2 (and to a lesser extent M0/M1) as underpowered, which
   matches the convergence warnings above. Worth stating the actual event
   counts in the paper rather than letting a reviewer compute this
   themselves.
2. **RQ4's asymmetry** (significant in Russian, not Croatian) invites the
   "did you p-hack the interaction structure" question, especially since
   M2 has the worst-conditioned fit of the three models.
3. **No multiplicity correction across RQ2/RQ3/RQ4/RQ5**, or across the
   optional 7-label sweep — deliberate, and defensible given the
   pre-registered single-model design, but a reviewer may ask for it
   anyway, especially for the appendix sweep.
4. **Croatian `mf` label** ("rich" forms covering both genders) is
   excluded from the outcome, same as `m+f` — worth one sentence in the
   paper confirming this is intentional (it is, per your spec) since it's
   a language-specific category that doesn't exist in Russian and a
   reviewer may ask why the exclusion rule differs across languages when
   it's actually just "the label doesn't occur in the other language."
5. **RU-Llama's two missing translations** are a real absence in the
   source files, not a labelling artifact — I'd say this explicitly in a
   footnote so nobody assumes it's a coding error on our end.
