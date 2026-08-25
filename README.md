# Emotion as an implicit gender cue in translation — analysis

Reproduces the GeBNLP 2026 analysis plan (mixed-effects logistic regression,
Russian + Croatian, RQ1–RQ5) from the three raw data files.

## How to run

```bash
cd project/
Rscript scripts/run_all.R
```

This runs, in order:

1. `scripts/01_build_long_table.R` — reads the three raw files, builds
   `output/long_table.csv`, and runs the two sanity checks from the spec
   (group-level m/f counts, `review_beauty_17_5.txt` self-test). **The script
   `quit(status = 1)`s if either check fails**, so a silent preprocessing bug
   can't slip through.
2. `scripts/02_fit_models.R` — fits M0/M1/M2 (+ the sensitivity check) for
   each language, saves model objects and OR/CI/LRT tables.
3. `scripts/03_forest_plot_and_exploratory.R` — RQ5 forest plot, plus the
   optional exploratory single-label sweep.

Total runtime: under a minute.

## Requirements

R 4.3.3, with:

| package | version |
|---|---|
| lme4 | 1.1.35.1 |
| Matrix | 1.6.5 |
| dplyr | 1.1.4 |
| tidyr | 1.3.1 |
| stringr | 1.5.1 |
| readr | 2.1.5 |
| readxl | 1.4.3 |
| broom.mixed | 0.2.9.4 |
| ggplot2 | 3.4.4 |

On Ubuntu: `apt-get install r-base-core r-cran-lme4 r-cran-matrix r-cran-broom.mixed r-cran-ggplot2 r-cran-dplyr r-cran-tidyr r-cran-readr r-cran-stringr r-cran-readxl`.

## Input files (put in `data/`)

- `emotions.xls` — the GoEmotions predictions file (196 × 42).
- `gender_russian.csv` — Russian gender labels (semicolon-delimited).
- `gender_croatian.csv` — Croatian gender labels (comma-delimited).

## Outputs (`output/`)

| file | what it is |
|---|---|
| `long_table.csv` | the analysis-ready long table (1289 rows: 637 RU + 652 HR) |
| `sanity_check_group_counts.csv` | recount vs. the spec's m/f numbers per group |
| `sanity_check_polarity.csv` | recount of the positive-vs-negative %feminine gap |
| `model_results_all.csv` | all fixed-effect ORs + 95% CIs, M0/M1/M2 + sensitivity, both languages |
| `lrt_summary.csv` | M0-vs-M1 (RQ2) and M1-vs-M2 (RQ4) likelihood-ratio tests |
| `rq5_comparison_table.csv` | RU vs HR M1 estimates, side by side |
| `forest_plot_rq5.png` | RQ5 forest plot |
| `exploratory_single_labels.csv` | optional appendix: 7-label single-emotion sweep |
| `convergence_summary.csv` | lme4 convergence-warning counts per model |
| `models_russian.rds`, `models_croatian.rds` | fitted model objects |
| `run_log.txt` | full console log from the last `run_all.R` run |

See `ANALYSIS_NOTES.md` for what I changed versus the plan, the actual
results, and where I'd expect a reviewer to push back.
