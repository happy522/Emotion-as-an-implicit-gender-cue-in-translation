# Emotion as an Implicit Gender Cue in Translation - GeBNLP 2026

Mixed-effects analysis of RQ1–RQ5 for the DiHuTra Russian/Croatian gender-assignment corpus, implemented independently in Python and R as a cross-check.

## Repository layout

```
data/                       emotions.xls, gender_russian.csv, gender_croatian.csv
Python/
  GeBNLP_RQ1.ipynb          RQ1 (polarity → gender)
  GeBNLP_RQ2_RQ3.ipynb      RQ2 (does emotion matter) + RQ3 (which direction)
  GeBNLP_RQ4_RQ5.ipynb      RQ4 (group interactions) + RQ5 (RU/HR side by side)
  output_rq1/, output_rq2_3/, output_rq4_5/   all CSV/PNG results
R/
  GeBNLP_RQ1_lme4.R
  GeBNLP_RQ2_RQ3_lme4.R
  GeBNLP_RQ4_RQ5_lme4.R
  rq1_r_output/, rq2_rq3_r_output/, rq4_rq5_r_output/   mirrors the Python outputs + saved .rds models
```

## How to run

1. Place the three raw files in `data/` (paths are auto-detected; several historical filenames are tried, see "Deviations" below).
2. **Python** - run the three notebooks top to bottom, in order (`RQ1` → `RQ2_RQ3` → `RQ4_RQ5`); each is self-contained but RQ4/RQ5 checks its M1 log-likelihoods against the values produced by RQ2/RQ3 and stops if they don't match. Outputs land in `output_rq*/`.
3. **R** - run the three `.R` scripts in the same order from the repo root (`Rscript R/GeBNLP_RQ1_lme4.R`, etc.). Each script auto-detects the raw files, fits the models with `lme4::glmer()`, and writes CSVs + `.rds` model objects to `rq*_r_output/`. If a script is run after its Python counterpart, it will also emit an R-vs-Python numerical comparison file.
4. There is no dependency of R on Python or vice versa - either can be run alone; the cross-check files are just skipped with a message if the other language's output isn't present yet.

## Package versions (as executed)

**Python**

| Package | Version |
|---|---|
| Python | 3.13.15 |
| numpy | 2.1.3 |
| pandas | 2.2.3 |
| scipy | 1.16.3 |
| statsmodels | 0.14.6 |
| matplotlib | 3.10.0 |
| openpyxl | 3.1.5 |
| xlrd | 2.0.2 |

**R**

| Package | Version |
|---|---|
| R | 4.6.0 |
| lme4 | 2.0-1 |
| Matrix | 1.7-5 |
| dplyr | 1.2.1 |
| tidyr | 1.3.2 |
| stringr | 1.6.0 |
| readr | 2.2.0 |
| readxl | 1.5.0 |
| tibble | 3.3.1 |
| ggplot2 | 4.0.3 |

# RQ1–RQ5 Results Summary

## RQ1 - Do positive reviews get feminine gender more often?

**Yes, in both languages.** After controlling for product category, translator/system group, and repeated translations of the same source review (random intercept), positive reviews (4–5★) had significantly higher odds of receiving feminine grammatical gender than negative reviews (1–2★):

- **Russian:** OR = 2.92, 95% CI [1.10, 7.73], p = .031
- **Croatian:** OR = 2.66, 95% CI [1.35, 5.24], p = .005

Both effects are statistically significant and point the same direction. The Croatian estimate is considerably more precise (narrower CI); the Russian CI is wide, so while the direction and significance are solid, the exact magnitude in Russian is uncertain - it could plausibly be anywhere from a ~10% increase in odds to a nearly 8-fold increase. Both results were independently reproduced in R (`lme4`) to within 0.001% of the Python values, and were stable when using the original numeric-star specification instead of binary polarity (Russian OR=1.43/star, p=.012; Croatian OR=1.39/star, p=.001).

**Summary:** Review sentiment is a genuine, replicated predictor of assigned gender - positive reviews pull toward feminine assignment in both Russian and Croatian translations.

---

## RQ2 - Does emotion matter at all (beyond polarity/category/group)?

**Weak, borderline evidence - stronger in Croatian than Russian, but not a confirmed language difference.** Adding the three emotion clusters (love, anger, sadness) to the model was tested via a 3-df likelihood-ratio test:

- **Russian:** χ²(3) = 6.40, p = .094 (does not reach .05)
- **Croatian:** χ²(3) = 8.01, p = .046 (reaches .05)

This pattern reproduced exactly in R and was stable under quadrature-resolution checks. However, it should **not** be read as "emotion matters for Croatian but not Russian" - that conclusion doesn't survive the sensitivity analysis: when love was measured as the single `goe_love` label instead of the broader cluster, **both** languages crossed p<.05 (Russian p=.041, Croatian p=.033). The honest conclusion is that emotion adds modest predictive value beyond stars/category/group, somewhat more consistently in Croatian, but this is not a robust cross-linguistic difference.

**Summary:** Emotion adds modest, borderline-significant predictive value beyond review sentiment and category, more consistently in Croatian than Russian - but this cross-language gap does not survive a measurement-robustness check.

---

## RQ3 h If emotion matters, does it point in the stereotyped direction?

**Yes** - all six point estimates (3 emotions × 2 languages) matched the pre-registered stereotype, though only one was statistically confirmed on its own:

| Emotion | Predicted | Russian OR [95% CI] | Croatian OR [95% CI] |
|---|---|---|---|
| Love | feminine (>1) | **1.64 [1.07, 2.50]** ✓ CI excludes 1 | 1.37 [0.99, 1.89] |
| Sadness | feminine (>1) | 1.27 [0.79, 2.04] | 1.33 [0.95, 1.86] |
| Anger | masculine (<1) | 0.81 [0.40, 1.63] | 0.72 [0.43, 1.19] |

Love was the strongest signal, and its robustness increased under the pre-specified sensitivity check: using the single `goe_love` score instead of the broader love/caring/desire cluster, **both** languages' CIs excluded 1 (Russian OR=1.73 [1.15, 2.61]; Croatian OR=1.41 [1.02, 1.95]). Anger and sadness were directionally correct in both languages but their CIs included 1, meaning "no effect" cannot be ruled out for those two individually with this sample size (139–143 source reviews per language).

**Summary:** Direction is uniform and consistent with psychological stereotype predictions (Plant et al., 2000) in all six tests. Love is the emotion with the clearest, most replicated feminine-gender association.

---

## RQ4 - Does the emotion effect differ across translator groups?

**Yes for Russian, not for Croatian.** The 12-df omnibus test (comparing a model with shared emotion slopes to one allowing each of the five groups its own slopes) gave:

- **Russian:** χ²(12) = 24.82, p = .016
- **Croatian:** χ²(12) = 15.12, p = .235

This was reproduced almost exactly in R (Russian LR=24.82/p=.0157; Croatian LR=15.12/p=.235) and was stable under both quadrature and numeric-star sensitivity checks. Descriptively, the Russian heterogeneity traces mainly to **love**: professional translators, students, and Llama show a strong love→feminine effect (ORs 2.3–2.6, all CIs excluding 1), while GPT-4 and Mistral show essentially no love effect (ORs near 1.0–1.1). Group-specific anger estimates in both languages are too imprecise to interpret individually - sparse feminine outcomes among the AI-translation groups produce extremely wide confidence intervals (e.g., Croatian Llama anger: OR=0.044, CI [0.0009, 2.19]).

One notably robust cross-language finding: **Llama shows a consistent, well-estimated love→feminine effect in both languages** (Russian OR=2.57 [1.19, 5.53]; Croatian OR=2.03 [1.09, 3.78]) - the single most replicable group-level result in the study.

**Summary:** Professional/student human translators (and, distinctively, Llama) are more emotion-sensitive - specifically love-sensitive - than GPT-4 and Mistral, at least in Russian. This should not be over-read as "no group differences exist in Croatian," only that the omnibus test doesn't confirm them there.

---

## RQ5 - Does the RU/HR pattern replicate?

**Yes, at the overall level** - the group-averaged effects are highly consistent across languages.

| Emotion | Russian OR [95% CI] | Croatian OR [95% CI] |
|---|---|---|
| Love | 1.64 [1.07, 2.50] | 1.37 [0.99, 1.89] |
| Anger | 0.81 [0.40, 1.63] | 0.72 [0.43, 1.19] |
| Sadness | 1.27 [0.79, 2.04] | 1.33 [0.95, 1.86] |

All three emotions point the same direction in both languages, effect sizes are similar in magnitude, and CIs overlap substantially - this is a genuine replication of the core RQ3 stereotype-consistent pattern. Per the pre-registered analysis plan, no formal cross-language significance test was run (Russian and Croatian were translated by different people), so this is reported as side-by-side estimates, not a "significant in one, not the other" claim. Additionally, as RQ1 showed, human translators use feminine gender considerably more often overall in Croatian than in Russian (baseline rates), even though the emotion effect sizes replicate closely across the two languages.

**Summary:** The core stereotype-consistent emotion pattern replicates well across Russian and Croatian, despite the two translation communities having different overall baseline rates of feminine assignment.

---

## Overall Synthesis
Positive review polarity was associated with higher odds of feminine gender assignment in both Russian and Croatian (RQ1). Adding emotion provided modest additional predictive information beyond polarity, category, and translator/system group, although this evidence was sensitive to emotion operationalization (RQ2). Across both languages, all love, sadness, and anger point estimates were in the pre-specified stereotype-consistent direction, with love providing the clearest evidence: Russian love had a primary-model CI excluding OR=1, and the single-love sensitivity analysis produced CIs excluding 1 in both languages (RQ3). Emotion effects varied significantly across translator/system groups in Russian but not in Croatian according to the omnibus interaction tests (RQ4). Descriptively, the Russian heterogeneity was particularly visible for love, with larger estimated associations for professional translators, students, and Llama than for GPT-4 and Mistral, but these individual differences were not formally established by pairwise interaction contrasts. Finally, the overall emotion-effect directions and magnitudes were highly similar across Russian and Croatian, providing evidence of cross-language consistency, although no formal cross-language difference or equivalence test was performed (RQ5).



