# Python replication (bambi/PyMC) — notes

The spec doesn't mandate a language, so this is a from-scratch, independent
Python replication of the whole analysis, run separately from the R version
in `scripts/` / `output/`. Everything here lives in `scripts_py/` / `output_py/`.

## Why not just port the R code line-for-line?

Python has no direct equivalent of R's `lme4::glmer` — a frequentist,
maximum-likelihood-fit mixed-effects **logistic** regression (Laplace
approximation). The realistic options are:

1. `statsmodels.BinomialBayesMixedGLM` — fast, but a variational
   approximation to the posterior, not something I'd trust for reported CIs.
2. `bambi` + `pymc` — full Bayesian mixed-effects logistic regression via
   MCMC (NUTS sampler), using R-style formula syntax
   (`feminine ~ stars + category + group + (1|review_id)`).

I used **bambi/PyMC**, because it's the only Python option that actually
estimates the posterior (not an approximation to it) rather than the
R version's frequentist point estimate. The tradeoff: it's a different
inferential framework, so some outputs don't map 1:1 onto the R results —
see below.

## What maps directly, and what doesn't

| R (frequentist, lme4) | Python (Bayesian, bambi/PyMC) |
|---|---|
| OR (exp of fixed-effect coefficient) | Same interpretation — posterior mean, exponentiated |
| 95% Wald confidence interval | 95% **highest-density interval (HDI)** of the posterior — a credible interval, not a confidence interval. Numerically close here because the priors are close to flat and N is moderate, but they answer a different question ("95% probability the true value is in this range" vs. "95% of such intervals would contain the true value across repeated sampling"). |
| Likelihood-ratio test (χ², df, p) for RQ2/RQ4 | **LOO (leave-one-out) cross-validation comparison** — reports `elpd_diff` (expected log predictive density difference) and its standard error, plus Bayesian model-averaging weights. This asks "which model predicts held-out data better," which is a different (arguably more useful) question than "is the LRT statistic significant," and doesn't reduce to a single p-value. |
| `isSingular()` / convergence warnings | **r_hat** (Gelman-Rubin statistic, should be < 1.01) and MCMC sampling diagnostics. All 8 models here converged cleanly (r_hat 1.000–1.005), no divergences — actually cleaner than the R fits, which had two persistent (confirmed-benign) convergence warnings on M0 and M2 from sparse `category` cells. |

## Results agree with R

`r_vs_python_comparison.csv` puts the M1 estimates for both frameworks side
by side. Every odds ratio agrees to within about 0.03–0.07, and every
interval that excludes 1 in the R Wald CI also excludes 1 in the Python
HDI, and vice versa. The LOO comparisons for RQ2/RQ4 also point the same
direction as the R likelihood-ratio tests in both languages:

- **RQ2** (does emotion matter?): weak evidence either way in both
  frameworks — Russian LOO slightly favors the simpler M0 (matches R's
  non-significant p=.116); Croatian LOO slightly favors M1 (matches R's
  marginal p=.055).
- **RQ4** (does group modulate the effect?): Russian LOO mildly favors the
  richer M2 (matches R's significant p=.018); Croatian LOO strongly favors
  the simpler M1 (matches R's non-significant p=.273, and more decisively
  so — M2 actively overfits in Croatian by LOO's reckoning).
- **RQ3** (direction): `goe_love`/`love_cluster` is again the only
  emotion predictor whose interval excludes 1 in Russian; same pattern in
  the single-label exploratory sweep.

This cross-framework agreement is a good sign — the substantive
conclusions in `ANALYSIS_NOTES.md` don't depend on the modeling framework
chosen.

## How to run

```bash
cd project/
bash scripts_py/run_all.sh
```

Runs, in order: `01_build_long_table.py` (independent Python data-prep +
sanity checks, mirrors `scripts/01_build_long_table.R`), `02_fit_models.py`
(fits per language — pass `russian` or `croatian` to run one at a time,
each takes ~3 minutes for all 4 models), `03_exploratory.py` (optional
single-label appendix, ~4 minutes per language), `04_combine_and_plot.py`
(builds the combined tables, forest plot, and R-vs-Python comparison).

## Requirements

```
pip install pandas numpy openpyxl bambi pymc arviz matplotlib netCDF4 --break-system-packages
```

Versions used: `bambi==0.20.0`, `pymc==6.3.1`, `arviz==1.3.0`,
`pandas==2.x`, Python 3.12.

## Outputs (`output_py/`)

| file | what it is |
|---|---|
| `long_table.csv` | independently rebuilt long table (identical to R's, verified row-for-row) |
| `sanity_check_group_counts.csv`, `sanity_check_polarity.csv` | same two sanity checks, run in Python |
| `model_results_all.csv` | all fixed-effect ORs + 95% HDIs, M0/M1/M2 + sensitivity, both languages |
| `loo_summary.csv` | LOO model-comparison results for RQ2 and RQ4 |
| `rq5_comparison_table.csv` | RU vs HR M1 estimates (Bayesian), side by side |
| `forest_plot_rq5_python.png` | RQ5 forest plot (Bayesian HDIs) |
| `exploratory_single_labels.csv` | optional appendix: 7-label sweep (Bayesian) |
| `r_vs_python_comparison.csv` | **the key cross-check file** — R Wald ORs/CIs next to Python Bayesian ORs/HDIs |
| `results_russian.pkl`, `results_croatian.pkl` | pickled tables + LOO comparison objects |

Note: `.nc` (arviz InferenceData / posterior trace) files aren't saved —
the sandbox this ran in didn't have a netCDF backend available for the
tree-structured `DataTree` format bambi 0.20 returns; only the summarized
tables were persisted. If you need the full posterior traces for further
diagnostics, add `pip install h5netcdf` and re-add
`idata.to_netcdf(...)` calls in `02_fit_models.py`.
