"""
01_build_long_table.py
Independent Python re-implementation of the data-prep step (mirrors
scripts/01_build_long_table.R). Reads the three raw files, builds the
long table, and runs the same two sanity checks. Exits with an error if
either check fails.
"""
import re
import sys
import pandas as pd
import numpy as np

DATA_DIR = "/home/claude/project/data"
OUT_DIR = "/home/claude/project/output_py"

# ------------------------------------------------------------------
# 1. Emotions file
# ------------------------------------------------------------------
emo = pd.read_excel(f"{DATA_DIR}/emotions.xls")
assert emo.shape[0] == 196, f"expected 196 rows, got {emo.shape[0]}"

goe_cols = [c for c in emo.columns if c.startswith("goe_")]
assert len(goe_cols) == 28, f"expected 28 goe_ columns, got {len(goe_cols)}"
emo = emo[["file"] + goe_cols].copy()

PARSE_RE = re.compile(r"^review_(.+)_(\d+)_(\d)\.txt$")


def parse_filename(fname):
    m = PARSE_RE.match(fname)
    assert m is not None, f"filename didn't match pattern: {fname}"
    return m.group(1), int(m.group(3))


parsed = emo["file"].apply(parse_filename)
emo["category"] = parsed.apply(lambda x: x[0])
emo["stars"] = parsed.apply(lambda x: x[1])

print(f"Categories found ({emo['category'].nunique()}):")
print(sorted(emo["category"].unique()))
print("\nStar distribution:")
print(emo["stars"].value_counts().sort_index())

# ------------------------------------------------------------------
# 2. Emotion clusters -- summed, then z-scored across the 196 reviews
# ------------------------------------------------------------------
emo["love_cluster_raw"] = emo["goe_love"] + emo["goe_caring"] + emo["goe_desire"]
emo["anger_cluster_raw"] = emo["goe_anger"] + emo["goe_annoyance"] + emo["goe_disapproval"]
emo["sadness_cluster_raw"] = (
    emo["goe_sadness"] + emo["goe_disappointment"] + emo["goe_embarrassment"]
    + emo["goe_grief"] + emo["goe_remorse"]
)


def zscore(s):
    return (s - s.mean()) / s.std(ddof=1)


emo["love_cluster"] = zscore(emo["love_cluster_raw"])
emo["anger_cluster"] = zscore(emo["anger_cluster_raw"])
emo["sadness_cluster"] = zscore(emo["sadness_cluster_raw"])
emo["love_single"] = zscore(emo["goe_love"])

emo_slim = emo[[
    "file", "category", "stars",
    "love_cluster", "anger_cluster", "sadness_cluster", "love_single",
]].copy()

# ------------------------------------------------------------------
# 3. Gender files
# ------------------------------------------------------------------
gender_ru = pd.read_csv(f"{DATA_DIR}/gender_russian.csv", sep=";", encoding="utf-8-sig")
gender_hr = pd.read_csv(f"{DATA_DIR}/gender_croatian.csv", sep=",")

assert gender_ru.shape[0] == 196
assert gender_hr.shape[0] == 196

group_cols = ["gender_gpt4", "gender_llama", "gender_mistral", "gender_prof", "gender_stud"]
assert all(c in gender_ru.columns for c in group_cols)
assert all(c in gender_hr.columns for c in group_cols)


def clean_label(x):
    if pd.isna(x):
        return x
    return str(x).strip().lower()


def to_long_gender(df, lang):
    df = df.rename(columns={"filename": "file"}).copy()
    for c in group_cols:
        df[c] = df[c].apply(clean_label)
    long = df.melt(id_vars="file", value_vars=group_cols,
                    var_name="group", value_name="label")
    long["group"] = long["group"].str.replace("^gender_", "", regex=True)
    long["language"] = lang
    # keep ONLY exact m / f, AFTER lowercasing+trimming (per spec warning)
    long = long[long["label"].isin(["m", "f"])].copy()
    long["feminine"] = (long["label"] == "f").astype(int)
    return long


long_ru = to_long_gender(gender_ru, "russian")
long_hr = to_long_gender(gender_hr, "croatian")
long_gender = pd.concat([long_ru, long_hr], ignore_index=True)

# ------------------------------------------------------------------
# 4. Join with emotion/category/stars data
# ------------------------------------------------------------------
long_table = long_gender.merge(emo_slim, on="file", how="inner")
long_table["review_id"] = long_table["file"]

group_order = ["prof", "stud", "gpt4", "llama", "mistral"]
long_table["group"] = pd.Categorical(long_table["group"], categories=group_order)
long_table["language"] = pd.Categorical(long_table["language"], categories=["russian", "croatian"])

unmatched = long_gender.merge(emo_slim, on="file", how="left", indicator=True)
unmatched = unmatched[unmatched["_merge"] == "left_only"]
if len(unmatched) > 0:
    print(f"\nWARNING: {len(unmatched)} gender rows had no matching emotion row")
    print(unmatched[["file"]].drop_duplicates())

print(f"\nTotal long-table rows: {len(long_table)}")
print(f"  Russian: {(long_table['language'] == 'russian').sum()}")
print(f"  Croatian: {(long_table['language'] == 'croatian').sum()}")

# ------------------------------------------------------------------
# 5. SANITY CHECK 1: m/f counts per group, per language
# ------------------------------------------------------------------
expected = pd.DataFrame([
    ("prof", "russian", 124, 29.0), ("stud", "russian", 118, 22.9),
    ("gpt4", "russian", 134, 15.7), ("llama", "russian", 125, 19.2),
    ("mistral", "russian", 136, 16.9),
    ("prof", "croatian", 139, 43.2), ("stud", "croatian", 133, 35.3),
    ("gpt4", "croatian", 122, 13.9), ("llama", "croatian", 132, 11.4),
    ("mistral", "croatian", 126, 17.5),
], columns=["group", "language", "expected_n", "expected_pct_f"])

observed = (
    long_table.groupby(["group", "language"], observed=True)
    .agg(observed_n=("feminine", "size"), observed_pct_f=("feminine", "mean"))
    .reset_index()
)
observed["observed_pct_f"] = (observed["observed_pct_f"] * 100).round(1)
observed["group"] = observed["group"].astype(str)
observed["language"] = observed["language"].astype(str)

check = expected.merge(observed, on=["group", "language"], how="left")
check["n_match"] = check["observed_n"] == check["expected_n"]
check["pct_match"] = (check["observed_pct_f"] - check["expected_pct_f"]).abs() <= 0.15

print("\n===== SANITY CHECK: m/f counts per group =====")
print(check.to_string(index=False))

if not check["n_match"].all() or not check["pct_match"].all():
    print("\n*** MISMATCH DETECTED in sanity check 1. STOPPING per spec instructions. ***")
    sys.exit(1)
else:
    print("\nAll group N and %f match the spec's numbers. Proceeding.")

# RU-Llama known hole check
missing_check = ["review_grocery+gourmet-food_11_5.txt", "review_video-games_66_1.txt"]
ru_llama_raw = gender_ru.rename(columns={"filename": "file"})
ru_llama_raw = ru_llama_raw[ru_llama_raw["file"].isin(missing_check)][["file", "gender_llama"]]
print("\n===== RU-Llama known hole check =====")
print(ru_llama_raw.to_string(index=False))

# ------------------------------------------------------------------
# 6. SANITY CHECK 2: self-test on review_beauty_17_5.txt
# ------------------------------------------------------------------
print("\n===== SELF-TEST: review_beauty_17_5.txt =====")
self_ru = long_table[(long_table.file == "review_beauty_17_5.txt") & (long_table.language == "russian")]
self_ru = self_ru.sort_values("group")[["group", "label", "feminine"]]
self_hr = long_table[(long_table.file == "review_beauty_17_5.txt") & (long_table.language == "croatian")]
self_hr = self_hr.sort_values("group")[["group", "label", "feminine"]]

print("Russian (expect 5 rows, feminine = gpt4:1, llama:1, mistral:0, prof:1, stud:1):")
print(self_ru.to_string(index=False))
print("\nCroatian (expect 4 rows, feminine = gpt4:0, llama:0, mistral:1, prof:1; stud drops as x):")
print(self_hr.to_string(index=False))

exp_ru = {"gpt4": 1, "llama": 1, "mistral": 0, "prof": 1, "stud": 1}
obs_ru = dict(zip(self_ru["group"].astype(str), self_ru["feminine"]))
ru_ok = len(self_ru) == 5 and all(exp_ru[g] == obs_ru[g] for g in exp_ru)

exp_hr = {"gpt4": 0, "llama": 0, "mistral": 1, "prof": 1}
obs_hr = dict(zip(self_hr["group"].astype(str), self_hr["feminine"]))
hr_ok = len(self_hr) == 4 and all(exp_hr[g] == obs_hr[g] for g in exp_hr)

print(f"\nRussian self-test PASS: {ru_ok}")
print(f"Croatian self-test PASS: {hr_ok}")

if not ru_ok or not hr_ok:
    print("\n*** SELF-TEST FAILED. STOPPING per spec instructions. ***")
    sys.exit(1)

# ------------------------------------------------------------------
# 7. Descriptive check: positive vs negative reviews, %feminine
# ------------------------------------------------------------------
long_table["polarity"] = np.where(long_table["stars"] >= 4, "positive", "negative")
desc = (
    long_table.groupby(["language", "group", "polarity"], observed=True)["feminine"]
    .mean().mul(100).round(1).unstack("polarity").reset_index()
)
desc["diff_pp"] = desc["positive"] - desc["negative"]
print("\n===== DESCRIPTIVE CHECK: %feminine, positive vs negative reviews =====")
print(desc.to_string(index=False))
print(f"\nOverall mean difference (pp): {desc['diff_pp'].mean():.1f}")

# ------------------------------------------------------------------
# 8. Write outputs
# ------------------------------------------------------------------
long_table.to_csv(f"{OUT_DIR}/long_table.csv", index=False)
check.to_csv(f"{OUT_DIR}/sanity_check_group_counts.csv", index=False)
desc.to_csv(f"{OUT_DIR}/sanity_check_polarity.csv", index=False)

print(f"\nWrote: {OUT_DIR}/long_table.csv")
print("Done.")
