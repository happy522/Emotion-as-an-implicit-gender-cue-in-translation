"""
04_combine_and_plot.py
Combines the per-language pickled model results into the final CSVs,
builds the RQ5 forest plot, and (if the R outputs exist) writes a direct
R-vs-Python comparison table.
"""
import pickle
import numpy as np
import pandas as pd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

OUT_DIR = "/home/claude/project/output_py"
R_OUT_DIR = "/home/claude/project/output"

with open(f"{OUT_DIR}/results_russian.pkl", "rb") as f:
    ru = pickle.load(f)
with open(f"{OUT_DIR}/results_croatian.pkl", "rb") as f:
    hr = pickle.load(f)

all_tables = pd.concat([ru["tables"], hr["tables"]], ignore_index=True)
all_tables.to_csv(f"{OUT_DIR}/model_results_all.csv", index=False)

rq5_terms = ["stars", "love_cluster", "anger_cluster", "sadness_cluster"]
rq5 = all_tables[(all_tables.model == "M1") & (all_tables.term.isin(rq5_terms))]
rq5 = rq5[["language", "term", "OR", "OR_hdi_low", "OR_hdi_high"]].sort_values(["term", "language"])
rq5.to_csv(f"{OUT_DIR}/rq5_comparison_table.csv", index=False)

# LOO summary
loo_rows = []
for lang, res in [("Russian", ru), ("Croatian", hr)]:
    d1, d2 = res["loo_m0_m1"], res["loo_m1_m2"]
    for name, d, base in [("M0 vs M1 (RQ2)", d1, "m0"), ("M1 vs M2 (RQ4)", d2, "m1")]:
        loo_rows.append({
            "language": lang, "comparison": name,
            "preferred_model": d.index[0],
            "elpd_diff_vs_preferred": d.loc[base, "elpd_diff"] if base in d.index else None,
            "dse": d.loc[base, "dse"] if base in d.index else None,
            "weight_preferred": d.iloc[0]["weight"],
        })
pd.DataFrame(loo_rows).to_csv(f"{OUT_DIR}/loo_summary.csv", index=False)

# ------------------------------------------------------------------
# Forest plot
# ------------------------------------------------------------------
term_labels = {
    "stars": "Stars (RQ1)",
    "love_cluster": "Love cluster (RQ3)",
    "anger_cluster": "Anger cluster (RQ3)",
    "sadness_cluster": "Sadness cluster (RQ3)",
}
order = ["sadness_cluster", "anger_cluster", "love_cluster", "stars"]
rq5 = rq5.assign(term_label=rq5["term"].map(term_labels))

fig, ax = plt.subplots(figsize=(9, 5.3))
colors = {"Russian": "#2c3e91", "Croatian": "#c0392b"}
y_positions = {t: i for i, t in enumerate(order)}
offset = {"Russian": 0.12, "Croatian": -0.12}

for lang in ["Russian", "Croatian"]:
    sub = rq5[rq5.language == lang]
    for _, row in sub.iterrows():
        y = y_positions[row["term"]] + offset[lang]
        ax.plot([row["OR_hdi_low"], row["OR_hdi_high"]], [y, y], color=colors[lang], lw=2)
        ax.scatter([row["OR"]], [y], color=colors[lang], s=60, zorder=3,
                   label=lang if row["term"] == order[0] else None)

ax.axvline(1, linestyle="--", color="grey", lw=1)
ax.set_xscale("log")
ax.set_yticks(list(y_positions.values()))
ax.set_yticklabels([term_labels[t] for t in order])
ax.set_xlabel("Odds ratio (log scale), 95% HDI")
fig.suptitle("RQ5: Russian vs Croatian -- odds ratios from M1 (Bayesian/bambi)",
             fontsize=13, fontweight="bold", x=0.02, ha="left", y=0.99)
ax.set_title("feminine ~ stars + category + group + love + anger + sadness + (1|review_id)",
             fontsize=8.5, color="grey", loc="left", pad=12)
ax.legend(loc="upper center", bbox_to_anchor=(0.5, -0.13), ncol=2, frameon=False)
ax.grid(axis="x", which="both", alpha=0.3)
ax.set_axisbelow(True)
plt.tight_layout(rect=[0, 0, 1, 0.94])
plt.savefig(f"{OUT_DIR}/forest_plot_rq5_python.png", dpi=200, bbox_inches="tight")
print("Saved forest plot.")

# ------------------------------------------------------------------
# R vs Python comparison (if R outputs are present)
# ------------------------------------------------------------------
import os
r_rq5_path = f"{R_OUT_DIR}/rq5_comparison_table.csv"
if os.path.exists(r_rq5_path):
    r_rq5 = pd.read_csv(r_rq5_path).rename(
        columns={"OR": "OR_R_Wald", "conf.low": "CI_low_R", "conf.high": "CI_high_R"})
    p_rq5 = rq5.rename(columns={"OR": "OR_Py_Bayes", "OR_hdi_low": "HDI_low_Py",
                                  "OR_hdi_high": "HDI_high_Py"})
    merged = r_rq5.merge(p_rq5, on=["language", "term"])
    merged = merged[["language", "term", "OR_R_Wald", "CI_low_R", "CI_high_R",
                      "OR_Py_Bayes", "HDI_low_Py", "HDI_high_Py"]]
    merged.to_csv(f"{OUT_DIR}/r_vs_python_comparison.csv", index=False)
    print("Saved R-vs-Python comparison table.")
else:
    print("R outputs not found -- skipping R-vs-Python comparison.")

print("Done.")
