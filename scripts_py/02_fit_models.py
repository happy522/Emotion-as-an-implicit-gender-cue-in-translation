"""
02_fit_models.py
Fits M0/M1/M2 as Bayesian mixed-effects logistic regressions (bambi/PyMC),
separately for Russian and Croatian, plus the sensitivity check.

This is NOT the same inferential framework as R's lme4::glmer (frequentist
maximum likelihood): bambi/PyMC does MCMC sampling, so instead of Wald
confidence intervals we report 95% highest-density intervals (HDI) on the
odds-ratio scale, and instead of a likelihood-ratio test for RQ2/RQ4 we
use LOO (leave-one-out cross-validation) model comparison.
"""
import warnings
warnings.filterwarnings("ignore")

import numpy as np
import pandas as pd
import bambi as bmb
import arviz as az

import sys as _sys

OUT_DIR = "/home/claude/project/output_py"
FIT_KW = dict(draws=1500, tune=1500, chains=4, cores=4, target_accept=0.95,
              progressbar=False, random_seed=42,
              idata_kwargs={"log_likelihood": True})

long_table = pd.read_csv(f"{OUT_DIR}/long_table.csv")
group_order = ["prof", "stud", "gpt4", "llama", "mistral"]
long_table["group"] = pd.Categorical(long_table["group"], categories=group_order)
long_table["category"] = long_table["category"].astype("category")
long_table["review_id"] = long_table["review_id"].astype("category")


def summarize_or(idata, model_name, lang_name):
    """Extract fixed-effect ORs + 95% HDI from an arviz InferenceData."""
    summ = az.summary(idata, ci_prob=0.95, ci_kind="hdi")
    # keep only population-level (fixed) effects -- bambi names them directly,
    # random effects are named "1|review_id_sigma" / "1|review_id_offset"
    fixed = summ[~summ.index.str.contains(r"\|", regex=True)]
    fixed = fixed.reset_index().rename(columns={"index": "term"})
    fixed["OR"] = np.exp(fixed["mean"])
    fixed["OR_hdi_low"] = np.exp(fixed["hdi95_lb"])
    fixed["OR_hdi_high"] = np.exp(fixed["hdi95_ub"])
    fixed["model"] = model_name
    fixed["language"] = lang_name
    return fixed[["language", "model", "term", "OR", "OR_hdi_low", "OR_hdi_high",
                   "mean", "sd", "r_hat"]]


def fit_language(df, lang_name):
    print(f"\n{'='*60}\nLANGUAGE: {lang_name}  (n={len(df)} obs, "
          f"{df['review_id'].nunique()} reviews)\n{'='*60}")

    m0_formula = "feminine ~ stars + category + group + (1|review_id)"
    m1_formula = ("feminine ~ stars + category + group + "
                  "love_cluster + anger_cluster + sadness_cluster + (1|review_id)")
    m2_formula = ("feminine ~ stars + category + group + "
                  "love_cluster + anger_cluster + sadness_cluster + "
                  "love_cluster:group + anger_cluster:group + sadness_cluster:group + "
                  "(1|review_id)")
    sens_formula = ("feminine ~ stars + category + group + "
                    "love_single + anger_cluster + sadness_cluster + (1|review_id)")

    models, idatas = {}, {}
    for name, formula in [("m0", m0_formula), ("m1", m1_formula),
                          ("m2", m2_formula), ("m1_sens", sens_formula)]:
        print(f"\nFitting {name} ...")
        model = bmb.Model(formula, df, family="bernoulli")
        idata = model.fit(**FIT_KW)
        models[name] = model
        idatas[name] = idata
        rhat_max = float(az.summary(idata)["r_hat"].max())
        print(f"  {name}: max r_hat = {rhat_max:.3f} "
              f"({'OK' if rhat_max < 1.01 else 'CHECK CONVERGENCE'})")

    # LOO comparison for RQ2 (m0 vs m1) and RQ4 (m1 vs m2)
    cmp_m0_m1 = az.compare({"m0": idatas["m0"], "m1": idatas["m1"]})
    cmp_m1_m2 = az.compare({"m1": idatas["m1"], "m2": idatas["m2"]})

    print("\n--- RQ2: LOO comparison M0 vs M1 ---")
    print(cmp_m0_m1)
    print("\n--- RQ4: LOO comparison M1 vs M2 ---")
    print(cmp_m1_m2)

    tables = pd.concat([
        summarize_or(idatas["m0"], "M0", lang_name),
        summarize_or(idatas["m1"], "M1", lang_name),
        summarize_or(idatas["m2"], "M2", lang_name),
        summarize_or(idatas["m1_sens"], "M1_sensitivity_love_single", lang_name),
    ], ignore_index=True)

    return {
        "tables": tables,
        "loo_m0_m1": cmp_m0_m1,
        "loo_m1_m2": cmp_m1_m2,
        "idatas": idatas,
    }


df_ru = long_table[long_table.language == "russian"].copy()
df_hr = long_table[long_table.language == "croatian"].copy()

which = _sys.argv[1] if len(_sys.argv) > 1 else "both"

results = {}
if which in ("russian", "both"):
    results["Russian"] = fit_language(df_ru, "Russian")
if which in ("croatian", "both"):
    results["Croatian"] = fit_language(df_hr, "Croatian")

import pickle
for lang, res in results.items():
    with open(f"{OUT_DIR}/results_{lang.lower()}.pkl", "wb") as f:
        pickle.dump({
            "tables": res["tables"],
            "loo_m0_m1": res["loo_m0_m1"],
            "loo_m1_m2": res["loo_m1_m2"],
        }, f)

print(f"\nDone fitting: {list(results.keys())}. Outputs in", OUT_DIR)
