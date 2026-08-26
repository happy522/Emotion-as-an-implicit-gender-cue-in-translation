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
