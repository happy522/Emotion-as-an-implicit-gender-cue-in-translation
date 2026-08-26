# Emotion as an Implicit Gender Cue in Translation — GeBNLP 2026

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
2. **Python** — run the three notebooks top to bottom, in order (`RQ1` → `RQ2_RQ3` → `RQ4_RQ5`); each is self-contained but RQ4/RQ5 checks its M1 log-likelihoods against the values produced by RQ2/RQ3 and stops if they don't match. Outputs land in `output_rq*/`.
3. **R** — run the three `.R` scripts in the same order from the repo root (`Rscript R/GeBNLP_RQ1_lme4.R`, etc.). Each script auto-detects the raw files, fits the models with `lme4::glmer()`, and writes CSVs + `.rds` model objects to `rq*_r_output/`. If a script is run after its Python counterpart, it will also emit an R-vs-Python numerical comparison file.
4. There is no dependency of R on Python or vice versa — either can be run alone; the cross-check files are just skipped with a message if the other language's output isn't present yet.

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

## What we changed from the original analysis plan, and why

- **Polarity coding.** The plan's M0 used numeric `stars`. We switched the *primary* specification to binary polarity (1–2★ = negative, 4–5★ = positive) because the corpus has no 3★ reviews at all — it's deliberately bimodal, so a binary contrast answers "do positive reviews get feminine gender more often" more directly than assuming a linear per-star effect across a missing midpoint. The original numeric-star model is retained and reported everywhere as a sensitivity/traceability check; conclusions were consistent under both codings.
- **`musical-instruments` exclusion from ML estimation.** This category has zero feminine outcomes in *both* languages after exact `m`/`f` filtering, which completely separates its fixed-effect coefficient under maximum likelihood. We kept it in all descriptive tables but excluded it from the model-fitting subset for M0/M1/M2. This is a substantive decision, not routine missing-data handling, and is flagged explicitly in every notebook.
- **File-name flexibility.** The raw files on disk (`emotions.xls`, `gender_russian.csv`, `gender_croatian.csv`) don't match the names in the original spec (`emotion_predicitions_new copy.xls`, `gender_disribtuion_in_translations_russian.csv`, `gender_distribution_in_translations_croatian.csv`). Both notebooks/scripts try a list of candidate names so either version works without editing paths.
- **Croatian row-count arithmetic.** The plan's own supplied per-group counts (139+133+122+132+126) sum to 652, not the "≈655" quoted in the text. We treated 652 as correct (it matches every individual group count) and used it as the validation target rather than chasing a typo.
- **Two independent implementations.** Every model was fit twice — a custom 30-point non-adaptive Gauss–Hermite quadrature GLMM in Python, and `lme4::glmer()` (nAGQ=25, adaptive quadrature) in R. All primary LRTs and coefficients matched to within numerical-integration tolerance (typically <0.001 on the LR statistic), which is reported as a robustness check rather than assumed.
- **RQ3/RQ4 interpretation guardrails.** We treat RQ3's three coefficients and RQ4's group-specific slopes as descriptive interpretation of one omnibus model, not as separate hypothesis tests — consistent with the plan's own instruction not to run "40 separate tests" again. Reporting text explicitly warns against phrasing like "significant in Russian but not Croatian" for both RQ2 and RQ4.
- **Single-`goe_love` sensitivity.** Implemented exactly as specified (appendix-only, cluster remains primary) for both RQ2 and RQ3, in both languages.

## What a reviewer would likely attack

- **Complete-separation handling.** Excluding `musical-instruments` from ML estimation is defensible but is a judgment call with alternatives (e.g., a penalized/Bayesian GLMM with weakly informative priors) that we did not pursue given the timeline. A reviewer could ask why we didn't.
- **RQ2's borderline Russian result.** χ²(3)=6.40, p=.094 sits just above conventional significance, and it *does* cross .05 under the single-`goe_love` sensitivity. A reviewer may push on whether the primary cluster-based non-significance for Russian is robust or measurement-dependent — we report both openly rather than picking whichever crosses .05.
- **Wide, sparse group-specific CIs in RQ4.** Several group×emotion slopes (especially anger, for GPT-4/Llama) have 95% CIs spanning two to three orders of magnitude because those groups have few feminine outcomes. The point estimates should not be over-interpreted, and we say so directly in the RQ4 output; a reviewer could still object to reporting such wide-CI cells at all.
- **Sample size.** 139–143 source reviews per language is a real constraint for a 12-df interaction model (RQ4); the omnibus test has limited power to detect anything but a fairly large group-level heterogeneity.
- **Two different quadrature schemes (non-adaptive Python vs. adaptive R).** We treat close agreement between them as validation, but a purist could argue the "real" primary implementation should be the standard, peer-reviewed `lme4` fit, with the custom Python code demoted to a secondary check (we lean this way for the final paper).
- **RQ5 is not a formal test.** As instructed, we never compute a Russian-vs-Croatian significance test; a reviewer might nonetheless want an explicit formal replication/interaction test (language × emotion) rather than eyeballed CI overlap, which we did not fit.
