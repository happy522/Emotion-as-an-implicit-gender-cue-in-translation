"""
03_exploratory.py
Optional appendix: single-label Bayesian sweep (7 labels that vary in the corpus).
"""
import warnings
warnings.filterwarnings("ignore")
import sys as _sys
import numpy as np
import pandas as pd
import bambi as bmb
import arviz as az

OUT_DIR = "/home/claude/project/output_py"
DATA_DIR = "/home/claude/project/data"
FIT_KW = dict(draws=1200, tune=1200, chains=4, cores=4, target_accept=0.95,
              progressbar=False, random_seed=42)

long_table = pd.read_csv(f"{OUT_DIR}/long_table.csv")
group_order = ["prof", "stud", "gpt4", "llama", "mistral"]
long_table["group"] = pd.Categorical(long_table["group"], categories=group_order)
long_table["category"] = long_table["category"].astype("category")
long_table["review_id"] = long_table["review_id"].astype("category")

emo = pd.read_excel(f"{DATA_DIR}/emotions.xls")
labels_to_test = ["goe_admiration", "goe_disappointment", "goe_love",
                   "goe_approval", "goe_disapproval", "goe_annoyance", "goe_joy"]

for lab in labels_to_test:
    z = (emo[lab] - emo[lab].mean()) / emo[lab].std(ddof=1)
    emo[lab + "_z"] = z

long_with_labels = long_table.merge(
    emo[["file"] + [l + "_z" for l in labels_to_test]], on="file", how="inner"
)

which = _sys.argv[1] if len(_sys.argv) > 1 else "both"
langs = []
if which in ("russian", "both"):
    langs.append(("russian", "Russian"))
if which in ("croatian", "both"):
    langs.append(("croatian", "Croatian"))

results = []
for lang_key, lang_name in langs:
    df = long_with_labels[long_with_labels.language == lang_key].copy()
    for lab in labels_to_test:
        zcol = lab + "_z"
        formula = f"feminine ~ stars + category + group + {zcol} + (1|review_id)"
        model = bmb.Model(formula, df, family="bernoulli")
        idata = model.fit(**FIT_KW)
        summ = az.summary(idata, ci_prob=0.95, ci_kind="hdi")
        row = summ.loc[zcol]
        results.append({
            "language": lang_name, "label": lab,
            "OR": np.exp(row["mean"]),
            "OR_hdi_low": np.exp(row["hdi95_lb"]),
            "OR_hdi_high": np.exp(row["hdi95_ub"]),
            "r_hat": row["r_hat"],
        })
        print(f"{lang_name} {lab}: OR={np.exp(row['mean']):.3f} "
              f"[{np.exp(row['hdi95_lb']):.3f}, {np.exp(row['hdi95_ub']):.3f}] "
              f"r_hat={row['r_hat']:.3f}")

out = pd.DataFrame(results)
suffix = which if which != "both" else "all"
out.to_csv(f"{OUT_DIR}/exploratory_single_labels_{suffix}.csv", index=False)
print("Done.")
