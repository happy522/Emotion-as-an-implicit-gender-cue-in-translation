# ============================================================
# GeBNLP 2026 — RQ2 + RQ3 frequentist GLMM in R (lme4)
# ============================================================
#
# RQ2:
# Does emotion improve prediction of assigned gender beyond
# review polarity, product category, and translator group?
#
# RQ3:
# Do the three M1 emotion coefficients point in the pre-specified
# stereotype-consistent directions?
#   love    -> feminine (OR > 1)
#   sadness -> feminine (OR > 1)
#   anger   -> masculine (OR < 1)
#
# RQ3 reuses the SAME primary M1; it is not a new primary model.
#
# PRIMARY MODELS (same as the Python RQ2 implementation):
#
# M0:
#   feminine ~ positive + category + group + (1 | review_id)
#
# M1:
#   feminine ~ positive + love_cluster_z + anger_cluster_z
#              + sadness_cluster_z + category + group
#              + (1 | review_id)
#
# RQ2 is answered by the M0-vs-M1 likelihood-ratio test (3 df).
#
# Important:
# - 1–2 stars = negative (positive=0)
# - 4–5 stars = positive (positive=1)
# - emotion clusters are constructed and z-standardized ONCE
#   across the 196 English source reviews BEFORE expansion to
#   the long translation table
# - only goe_* columns are used; cardiff_* is ignored
# - only exact m/f labels are modelled after lowercasing/stripping
# - musical-instruments is excluded ONLY from the current
#   maximum-likelihood estimation subset because it has zero
#   feminine outcomes after m/f filtering in both languages
# - Russian and Croatian are fit separately
#
# Required packages:
# install.packages(c(
#   "dplyr", "tidyr", "stringr", "readr",
#   "readxl", "lme4", "tibble"
# ))
# ============================================================

required_packages <- c(
  "dplyr", "tidyr", "stringr", "readr",
  "readxl", "lme4", "tibble"
)

missing_packages <- required_packages[
  !vapply(required_packages, requireNamespace, logical(1), quietly = TRUE)
]

if (length(missing_packages) > 0) {
  stop(
    "Install these packages first: ",
    paste(missing_packages, collapse = ", ")
  )
}

library(dplyr)
library(tidyr)
library(stringr)
library(readr)
library(readxl)
library(lme4)
library(tibble)


# ------------------------------------------------------------

# 1. FILE PATHS
# ------------------------------------------------------------

first_existing <- function(paths) {
  existing <- paths[file.exists(paths)]
  if (length(existing) == 0) return(NA_character_)
  existing[[1]]
}

EMOTION_FILE <- first_existing(c(
  "emotions.xlsx",
  "emotions(1).xlsx",
  "emotion_predicitions_new copy.xlsx",
  "emotions.xls",
  "emotions(1).xls",
  "emotion_predicitions_new copy.xls"
))

RUSSIAN_FILE <- first_existing(c(
  "gender_russian.csv",
  "gender_russian(1).csv",
  "gender_disribtuion_in_translations_russian.csv"
))

CROATIAN_FILE <- first_existing(c(
  "gender_croatian.csv",
  "gender_croatian(1).csv",
  "gender_distribution_in_translations_croatian.csv"
))

if (is.na(EMOTION_FILE)) stop("Emotion spreadsheet not found.")
if (is.na(RUSSIAN_FILE)) stop("Russian gender CSV not found.")
if (is.na(CROATIAN_FILE)) stop("Croatian gender CSV not found.")

OUTPUT_DIR <- "rq2_rq3_r_output"
dir.create(OUTPUT_DIR, showWarnings = FALSE)

cat("Emotion file:", EMOTION_FILE, "\n")
cat("Russian file:", RUSSIAN_FILE, "\n")
cat("Croatian file:", CROATIAN_FILE, "\n")
cat("Output directory:", normalizePath(OUTPUT_DIR), "\n")


# ------------------------------------------------------------

# 2. READ RAW FILES
# ------------------------------------------------------------

emotion_raw <- read_excel(EMOTION_FILE)

ru_raw <- read_delim(
  RUSSIAN_FILE,
  delim = ";",
  show_col_types = FALSE,
  trim_ws = FALSE
)

hr_raw <- read_csv(
  CROATIAN_FILE,
  show_col_types = FALSE,
  trim_ws = FALSE
)

stopifnot(nrow(emotion_raw) == 196)
stopifnot(nrow(ru_raw) == 196)
stopifnot(nrow(hr_raw) == 196)

cat("\nRaw rows:\n")
cat("Emotion:", nrow(emotion_raw), "\n")
cat("Russian:", nrow(ru_raw), "\n")
cat("Croatian:", nrow(hr_raw), "\n")


# ------------------------------------------------------------

# 3. BUILD EMOTION CLUSTERS AT THE 196-REVIEW LEVEL
# ------------------------------------------------------------

goe_cols <- names(emotion_raw)[str_starts(names(emotion_raw), "goe_")]

required_goe <- c(
  "goe_love", "goe_caring", "goe_desire",
  "goe_anger", "goe_annoyance", "goe_disapproval",
  "goe_sadness", "goe_disappointment", "goe_embarrassment",
  "goe_grief", "goe_remorse"
)

missing_goe <- setdiff(required_goe, goe_cols)
if (length(missing_goe) > 0) {
  stop(
    "Missing required GoEmotions columns: ",
    paste(missing_goe, collapse = ", ")
  )
}

# Cardiff columns are deliberately never selected.
review_level <- emotion_raw |>
  select(file, all_of(goe_cols)) |>
  rename(filename = file) |>
  mutate(across(all_of(goe_cols), as.numeric)) |>
  extract(
    filename,
    into = c("category", "review_number", "stars"),
    regex = "^review_(.+)_(\\d+)_(\\d)\\.txt$",
    remove = FALSE,
    convert = TRUE
  ) |>
  mutate(
    stars = as.integer(stars),
    positive = case_when(
      stars %in% c(1L, 2L) ~ 0L,
      stars %in% c(4L, 5L) ~ 1L,
      TRUE ~ NA_integer_
    ),
    love_cluster_raw =
      goe_love + goe_caring + goe_desire,
    anger_cluster_raw =
      goe_anger + goe_annoyance + goe_disapproval,
    sadness_cluster_raw =
      goe_sadness + goe_disappointment +
      goe_embarrassment + goe_grief + goe_remorse
  )

stopifnot(nrow(review_level) == 196)
stopifnot(n_distinct(review_level$filename) == 196)
stopifnot(setequal(unique(review_level$stars), c(1L, 2L, 4L, 5L)))
stopifnot(!any(is.na(review_level$positive)))

# R's sd() is the sample SD (denominator n-1), matching
# pandas .std(ddof=1) in the Python notebook.
zscore_review_level <- function(x) {
  (x - mean(x)) / sd(x)
}

review_level <- review_level |>
  mutate(
    love_cluster_z = zscore_review_level(love_cluster_raw),
    anger_cluster_z = zscore_review_level(anger_cluster_raw),
    sadness_cluster_z = zscore_review_level(sadness_cluster_raw),

    # Pre-specified appendix sensitivity measure.
    # Standardize the single goe_love score at the SAME
    # 196-review source level.
    goe_love_z = zscore_review_level(goe_love)
  )

cluster_z <- c(
  "love_cluster_z",
  "anger_cluster_z",
  "sadness_cluster_z"
)

z_check <- tibble(
  cluster = cluster_z,
  mean = vapply(review_level[cluster_z], mean, numeric(1)),
  sample_sd = vapply(review_level[cluster_z], sd, numeric(1)),
  min = vapply(review_level[cluster_z], min, numeric(1)),
  max = vapply(review_level[cluster_z], max, numeric(1))
)

print(z_check)

stopifnot(all(abs(z_check$mean) < 1e-12))
stopifnot(all(abs(z_check$sample_sd - 1) < 1e-12))

stopifnot(abs(mean(review_level$goe_love_z)) < 1e-12)
stopifnot(abs(sd(review_level$goe_love_z) - 1) < 1e-12)

cluster_correlations <- cor(
  review_level[, cluster_z],
  use = "complete.obs"
)

cat("\nEmotion-cluster correlations across 196 reviews:\n")
print(round(cluster_correlations, 3))


# ------------------------------------------------------------

# 4. CLEAN GENDER FILES + CONVERT TO LONG FORMAT
# ------------------------------------------------------------

GROUP_ORDER <- c(
  "prof", "stud", "gpt4", "llama", "mistral"
)

CATEGORY_ORDER <- c(
  "beauty",
  "books",
  "cd+vinyl",
  "cell-phones+accessories",
  "grocery+gourmet-food",
  "health+care",
  "home+kitchen",
  "movies+TV",
  "musical-instruments",
  "patio+lawn+garden",
  "pet_supplies",
  "sports+outdoors",
  "toys-and-games",
  "video-games"
)

prepare_gender_data <- function(df, language) {

  long <- df |>
    pivot_longer(
      cols = starts_with("gender_"),
      names_to = "group",
      values_to = "gender"
    ) |>
    mutate(
      group = str_remove(group, "^gender_"),

      # IMPORTANT: normalize BEFORE filtering.
      gender_clean = str_to_lower(
        str_trim(as.character(gender))
      )
    ) |>
    extract(
      filename,
      into = c("category", "review_number", "stars"),
      regex = "^review_(.+)_(\\d+)_(\\d)\\.txt$",
      remove = FALSE,
      convert = TRUE
    )

  if (
    any(is.na(long$category)) ||
    any(is.na(long$review_number)) ||
    any(is.na(long$stars))
  ) {
    stop("At least one filename could not be parsed.")
  }

  long |>
    mutate(
      review_id = str_remove(filename, "\\.txt$"),
      stars = as.integer(stars)
    ) |>
    filter(gender_clean %in% c("m", "f")) |>
    mutate(
      feminine = as.integer(gender_clean == "f"),
      positive = case_when(
        stars %in% c(1L, 2L) ~ 0L,
        stars %in% c(4L, 5L) ~ 1L,
        TRUE ~ NA_integer_
      ),
      language = language
    )
}

ru <- prepare_gender_data(ru_raw, "Russian")
hr <- prepare_gender_data(hr_raw, "Croatian")

stopifnot(nrow(ru) == 637)
stopifnot(nrow(hr) == 652)


# ------------------------------------------------------------

# 5. VERIFY THE THREE FILES REFER TO THE SAME SOURCE REVIEWS
# ------------------------------------------------------------

stopifnot(setequal(review_level$filename, ru_raw$filename))
stopifnot(setequal(review_level$filename, hr_raw$filename))
stopifnot(setequal(ru_raw$filename, hr_raw$filename))


# ------------------------------------------------------------

# 6. MERGE REVIEW-LEVEL EMOTIONS INTO LONG GENDER TABLES
# ------------------------------------------------------------

emotion_keep <- review_level |>
  select(filename, all_of(cluster_z), goe_love_z)

stopifnot(n_distinct(emotion_keep$filename) == nrow(emotion_keep))

ru_n_before <- nrow(ru)
hr_n_before <- nrow(hr)

ru <- ru |>
  left_join(emotion_keep, by = "filename")

hr <- hr |>
  left_join(emotion_keep, by = "filename")

stopifnot(nrow(ru) == ru_n_before)
stopifnot(nrow(hr) == hr_n_before)
stopifnot(!any(is.na(ru[, cluster_z])))
stopifnot(!any(is.na(hr[, cluster_z])))
stopifnot(!any(is.na(ru$goe_love_z)))
stopifnot(!any(is.na(hr$goe_love_z)))

# The same English source review must have the same emotion
# z-scores in RU and HR.
ru_em <- ru |>
  distinct(filename, across(all_of(cluster_z)), goe_love_z) |>
  arrange(filename)

hr_em <- hr |>
  distinct(filename, across(all_of(cluster_z)), goe_love_z) |>
  arrange(filename)

common_em <- inner_join(
  ru_em,
  hr_em,
  by = "filename",
  suffix = c("_RU", "_HR")
)

for (v in cluster_z) {
  stopifnot(
    isTRUE(
      all.equal(
        common_em[[paste0(v, "_RU")]],
        common_em[[paste0(v, "_HR")]],
        tolerance = 1e-12
      )
    )
  )
}

stopifnot(
  isTRUE(
    all.equal(
      common_em$goe_love_z_RU,
      common_em$goe_love_z_HR,
      tolerance = 1e-12
    )
  )
)

cat("\nEmotion merge and RU/HR equality checks PASSED.\n")


# ------------------------------------------------------------

# 7. PREPROCESSING SANITY CHECKS
# ------------------------------------------------------------

gender_summary <- function(df) {
  df |>
    group_by(group) |>
    summarise(
      N = n(),
      F = sum(feminine),
      M = N - F,
      percent_feminine = 100 * mean(feminine),
      .groups = "drop"
    )
}

expected <- tribble(
  ~language,  ~group,    ~expected_N, ~expected_pct_f,
  "Russian",  "prof",            124,            29.0,
  "Russian",  "stud",            118,            22.9,
  "Russian",  "gpt4",            134,            15.7,
  "Russian",  "llama",           125,            19.2,
  "Russian",  "mistral",         136,            16.9,
  "Croatian", "prof",            139,            43.2,
  "Croatian", "stud",            133,            35.3,
  "Croatian", "gpt4",            122,            13.9,
  "Croatian", "llama",           132,            11.4,
  "Croatian", "mistral",         126,            17.5
)

observed <- bind_rows(
  gender_summary(ru) |>
    mutate(language = "Russian"),
  gender_summary(hr) |>
    mutate(language = "Croatian")
) |>
  mutate(group = as.character(group)) |>
  select(language, group, N, percent_feminine)

sanity <- observed |>
  left_join(expected, by = c("language", "group")) |>
  mutate(
    N_match = N == expected_N,
    pct_match = abs(percent_feminine - expected_pct_f) <= 0.15
  )

print(sanity)

stopifnot(all(sanity$N_match))
stopifnot(all(sanity$pct_match))

# Known review-level self-test.
group_test_order <- c(
  "gpt4", "llama", "mistral", "prof", "stud"
)

ru_test <- ru |>
  filter(filename == "review_beauty_17_5.txt") |>
  mutate(order = match(group, group_test_order)) |>
  arrange(order)

hr_test <- hr |>
  filter(filename == "review_beauty_17_5.txt") |>
  mutate(order = match(group, group_test_order)) |>
  arrange(order)

stopifnot(
  identical(
    ru_test$feminine,
    c(1L, 1L, 0L, 1L, 1L)
  )
)

stopifnot(
  identical(
    hr_test$feminine,
    c(0L, 0L, 1L, 1L)
  )
)

cat("\nAll preprocessing sanity checks PASSED.\n")


# ------------------------------------------------------------

# 8. CHECK COMPLETE SEPARATION BY CATEGORY
# ------------------------------------------------------------

category_outcome_table <- function(df) {

  df |>
    mutate(
      outcome = if_else(
        feminine == 1L,
        "feminine_N",
        "masculine_N"
      )
    ) |>
    count(category, outcome) |>
    complete(
      category,
      outcome = c("masculine_N", "feminine_N"),
      fill = list(n = 0)
    ) |>
    pivot_wider(
      names_from = outcome,
      values_from = n
    ) |>
    arrange(category)
}

find_separated_categories <- function(df) {

  tab <- category_outcome_table(df)

  separated <- tab |>
    filter(
      masculine_N == 0 |
      feminine_N == 0
    ) |>
    pull(category) |>
    as.character()

  list(
    categories = separated,
    table = tab
  )
}

sep_ru <- find_separated_categories(ru)
sep_hr <- find_separated_categories(hr)

cat(
  "\nSeparated categories in RU:",
  paste(sep_ru$categories, collapse = ", "),
  "\n"
)

cat(
  "Separated categories in HR:",
  paste(sep_hr$categories, collapse = ", "),
  "\n"
)

stopifnot(
  identical(
    sep_ru$categories,
    "musical-instruments"
  )
)

stopifnot(
  identical(
    sep_hr$categories,
    "musical-instruments"
  )
)

# Match the provisional Python ML analysis exactly:
# exclude the separated category ONLY from ML estimation.
model_ru <- ru |>
  filter(
    !category %in% sep_ru$categories
  ) |>
  mutate(
    group = factor(group, levels = GROUP_ORDER),
    category = factor(
      category,
      levels = CATEGORY_ORDER[
        CATEGORY_ORDER != "musical-instruments"
      ]
    )
  ) |>
  droplevels()

model_hr <- hr |>
  filter(
    !category %in% sep_hr$categories
  ) |>
  mutate(
    group = factor(group, levels = GROUP_ORDER),
    category = factor(
      category,
      levels = CATEGORY_ORDER[
        CATEGORY_ORDER != "musical-instruments"
      ]
    )
  ) |>
  droplevels()

stopifnot(nrow(model_ru) == 607)
stopifnot(nrow(model_hr) == 613)

cat("\nRU model rows:", nrow(model_ru), "\n")
cat("HR model rows:", nrow(model_hr), "\n")


# ------------------------------------------------------------

# 9. FIT M0 AND M1 WITH lme4::glmer
# ------------------------------------------------------------

N_AGQ <- 25L

fit_m0 <- function(df) {

  glmer(
    feminine ~
      positive +
      category +
      group +
      (1 | review_id),
    data = df,
    family = binomial(link = "logit"),
    nAGQ = N_AGQ,
    control = glmerControl(
      optimizer = "bobyqa",
      optCtrl = list(maxfun = 200000)
    )
  )
}

fit_m1 <- function(df) {

  glmer(
    feminine ~
      positive +
      love_cluster_z +
      anger_cluster_z +
      sadness_cluster_z +
      category +
      group +
      (1 | review_id),
    data = df,
    family = binomial(link = "logit"),
    nAGQ = N_AGQ,
    control = glmerControl(
      optimizer = "bobyqa",
      optCtrl = list(maxfun = 200000)
    )
  )
}

m0_ru <- fit_m0(model_ru)
m1_ru <- fit_m1(model_ru)

m0_hr <- fit_m0(model_hr)
m1_hr <- fit_m1(model_hr)

stopifnot(nobs(m0_ru) == nobs(m1_ru))
stopifnot(nobs(m0_hr) == nobs(m1_hr))
stopifnot(nobs(m0_ru) == 607)
stopifnot(nobs(m0_hr) == 613)

cat("\nRussian M0:\n")
print(summary(m0_ru))

cat("\nRussian M1:\n")
print(summary(m1_ru))

cat("\nCroatian M0:\n")
print(summary(m0_hr))

cat("\nCroatian M1:\n")
print(summary(m1_hr))


# ------------------------------------------------------------

# 10. MODEL DIAGNOSTICS
# ------------------------------------------------------------

diagnostics <- tibble(
  language = c("Russian", "Russian", "Croatian", "Croatian"),
  model = c("M0", "M1", "M0", "M1"),
  singular = c(
    isSingular(m0_ru, tol = 1e-4),
    isSingular(m1_ru, tol = 1e-4),
    isSingular(m0_hr, tol = 1e-4),
    isSingular(m1_hr, tol = 1e-4)
  ),
  convergence_message = c(
    paste(m0_ru@optinfo$conv$lme4$messages, collapse = " | "),
    paste(m1_ru@optinfo$conv$lme4$messages, collapse = " | "),
    paste(m0_hr@optinfo$conv$lme4$messages, collapse = " | "),
    paste(m1_hr@optinfo$conv$lme4$messages, collapse = " | ")
  )
) |>
  mutate(
    convergence_message = if_else(
      convergence_message == "",
      NA_character_,
      convergence_message
    )
  )

cat("\nDiagnostics:\n")
print(diagnostics)


# ------------------------------------------------------------

# 11. RQ2: M0-vs-M1 LIKELIHOOD-RATIO TEST
# ------------------------------------------------------------

lrt_manual <- function(m0, m1, language) {

  ll0_obj <- logLik(m0)
  ll1_obj <- logLik(m1)

  ll0 <- as.numeric(ll0_obj)
  ll1 <- as.numeric(ll1_obj)

  df0 <- attr(ll0_obj, "df")
  df1 <- attr(ll1_obj, "df")
  df_added <- df1 - df0

  lr <- 2 * (ll1 - ll0)

  tibble(
    language = language,
    M0_logLik = ll0,
    M1_logLik = ll1,
    LR_chi2 = lr,
    df = df_added,
    p_LRT = pchisq(
      lr,
      df = df_added,
      lower.tail = FALSE
    ),
    M0_random_intercept_SD =
      as.data.frame(VarCorr(m0)) |>
      filter(grp == "review_id", is.na(var2)) |>
      slice(1) |>
      pull(sdcor),
    M1_random_intercept_SD =
      as.data.frame(VarCorr(m1)) |>
      filter(grp == "review_id", is.na(var2)) |>
      slice(1) |>
      pull(sdcor),
    n_obs = nobs(m1),
    n_reviews = n_distinct(model.frame(m1)$review_id),
    nAGQ = N_AGQ
  )
}

rq2_lrt_r <- bind_rows(
  lrt_manual(m0_ru, m1_ru, "Russian"),
  lrt_manual(m0_hr, m1_hr, "Croatian")
)

stopifnot(all(rq2_lrt_r$df == 3))

cat("\nRQ2 M0-vs-M1 LRT (manual from logLik):\n")
print(rq2_lrt_r)


# ------------------------------------------------------------

# 12. SECOND CHECK: lme4::anova() MUST MATCH MANUAL LRT
# ------------------------------------------------------------

anova_ru <- anova(m0_ru, m1_ru, test = "Chisq")
anova_hr <- anova(m0_hr, m1_hr, test = "Chisq")

cat("\nRussian anova(M0, M1, test='Chisq'):\n")
print(anova_ru)

cat("\nCroatian anova(M0, M1, test='Chisq'):\n")
print(anova_hr)

anova_check <- tibble(
  language = c("Russian", "Croatian"),
  LR_manual = rq2_lrt_r$LR_chi2,
  p_manual = rq2_lrt_r$p_LRT,
  LR_anova = c(
    anova_ru$Chisq[2],
    anova_hr$Chisq[2]
  ),
  p_anova = c(
    anova_ru$`Pr(>Chisq)`[2],
    anova_hr$`Pr(>Chisq)`[2]
  )
) |>
  mutate(
    abs_delta_LR = abs(LR_manual - LR_anova),
    abs_delta_p = abs(p_manual - p_anova)
  )

cat("\nManual LRT vs lme4::anova verification:\n")
print(anova_check)

stopifnot(all(anova_check$abs_delta_LR < 1e-8))
stopifnot(all(anova_check$abs_delta_p < 1e-10))


# ------------------------------------------------------------

# 13. DIRECT R-vs-PYTHON LRT VERIFICATION
# ------------------------------------------------------------
#
# Verified Python 30-point non-adaptive quadrature values:
#
# Russian:
#   M0 logLik = -216.396959
#   M1 logLik = -213.198775
#   LR = 6.396369
#   p = 0.093840
#
# Croatian:
#   M0 logLik = -259.767696
#   M1 logLik = -255.761912
#   LR = 8.011568
#   p = 0.045773
#
# R uses adaptive GH quadrature (nAGQ=25), so tiny numerical
# differences are acceptable. We report the exact differences
# rather than demanding bit-for-bit equality.
# ------------------------------------------------------------

python_reference <- tribble(
  ~language,
  ~python_M0_logLik,
  ~python_M1_logLik,
  ~python_LR_chi2,
  ~python_p_LRT,
  ~python_M0_random_SD,
  ~python_M1_random_SD,
  "Russian",
  -216.396959,
  -213.198775,
  6.396369,
  0.093840,
  1.874310,
  1.707217,
  "Croatian",
  -259.767696,
  -255.761912,
  8.011568,
  0.045773,
  1.265064,
  1.181074
)

comparison <- rq2_lrt_r |>
  left_join(
    python_reference,
    by = "language"
  ) |>
  mutate(
    delta_M0_logLik_R_minus_Python =
      M0_logLik - python_M0_logLik,
    delta_M1_logLik_R_minus_Python =
      M1_logLik - python_M1_logLik,
    delta_LR_R_minus_Python =
      LR_chi2 - python_LR_chi2,
    delta_p_R_minus_Python =
      p_LRT - python_p_LRT,
    abs_delta_LR =
      abs(delta_LR_R_minus_Python),
    abs_delta_p =
      abs(delta_p_R_minus_Python),

    # These are verification flags, not statistical thresholds.
    # They simply identify whether the independent numerical
    # implementations agree very closely.
    LR_close = abs_delta_LR < 0.02,
    p_close = abs_delta_p < 0.002,
    implementation_match = LR_close & p_close
  )

cat("\nR vs Python RQ2 LRT comparison:\n")
print(comparison)

if (all(comparison$implementation_match)) {
  cat(
    "\nVERIFICATION PASSED: R and Python give substantively",
    "the same M0-vs-M1 LRT values.\n"
  )
} else {
  cat(
    "\nWARNING: R and Python differ more than the pre-specified",
    "numerical comparison tolerance. Inspect the comparison",
    "table before interpreting RQ2.\n"
  )
}


# ------------------------------------------------------------

# 14. RQ3: DIRECTION OF THE M1 EMOTION COEFFICIENTS
# ------------------------------------------------------------
#
# RQ3 is NOT a new model. We read the same M1 used for RQ2.
#
# Pre-specified expectations:
#   love    -> feminine  => beta > 0, OR > 1
#   sadness -> feminine  => beta > 0, OR > 1
#   anger   -> masculine => beta < 0, OR < 1
#
# Because predictors are z-standardized, OR is interpreted per
# 1-SD increase in the corresponding source-review emotion score.
# ------------------------------------------------------------

extract_emotion_terms <- function(model, language) {

  coefs <- coef(summary(model))

  terms <- c(
    "love_cluster_z",
    "anger_cluster_z",
    "sadness_cluster_z"
  )

  beta <- coefs[terms, "Estimate"]
  se <- coefs[terms, "Std. Error"]
  z <- coefs[terms, "z value"]
  p <- coefs[terms, "Pr(>|z|)"]

  z975 <- qnorm(0.975)

  tibble(
    language = language,
    term = terms,
    beta = as.numeric(beta),
    SE = as.numeric(se),
    OR = exp(beta),
    CI_low = exp(beta - z975 * se),
    CI_high = exp(beta + z975 * se),
    z = as.numeric(z),
    p_Wald = as.numeric(p)
  )
}

m1_emotions_r <- bind_rows(
  extract_emotion_terms(m1_ru, "Russian"),
  extract_emotion_terms(m1_hr, "Croatian")
)

rq3_results_r <- m1_emotions_r |>
  mutate(
    emotion = case_when(
      term == "love_cluster_z" ~ "love",
      term == "anger_cluster_z" ~ "anger",
      term == "sadness_cluster_z" ~ "sadness",
      TRUE ~ NA_character_
    ),

    expected_direction = case_when(
      emotion %in% c("love", "sadness") ~ "feminine",
      emotion == "anger" ~ "masculine",
      TRUE ~ NA_character_
    ),

    expected_OR_relation = case_when(
      emotion %in% c("love", "sadness") ~ "> 1",
      emotion == "anger" ~ "< 1",
      TRUE ~ NA_character_
    ),

    observed_direction = case_when(
      emotion %in% c("love", "sadness") & beta > 0 ~ "feminine",
      emotion %in% c("love", "sadness") & beta < 0 ~ "masculine",
      emotion == "anger" & beta < 0 ~ "masculine",
      emotion == "anger" & beta > 0 ~ "feminine",
      TRUE ~ "null"
    ),

    stereotype_consistent = case_when(
      emotion %in% c("love", "sadness") ~ beta > 0,
      emotion == "anger" ~ beta < 0,
      TRUE ~ NA
    ),

    CI_entirely_expected_direction = case_when(
      emotion %in% c("love", "sadness") ~ CI_low > 1,
      emotion == "anger" ~ CI_high < 1,
      TRUE ~ NA
    )
  ) |>
  select(
    language,
    emotion,
    term,
    beta,
    SE,
    OR,
    CI_low,
    CI_high,
    z,
    p_Wald,
    expected_direction,
    expected_OR_relation,
    observed_direction,
    stereotype_consistent,
    CI_entirely_expected_direction
  )

cat("\nRQ3 primary directional results:\n")
print(rq3_results_r)

cat(
  "\nNumber of stereotype-consistent point estimates:",
  sum(rq3_results_r$stereotype_consistent),
  "of",
  nrow(rq3_results_r),
  "\n"
)

cat(
  "Number whose 95% CI lies entirely on the expected side of OR=1:",
  sum(rq3_results_r$CI_entirely_expected_direction),
  "of",
  nrow(rq3_results_r),
  "\n"
)


# ------------------------------------------------------------
# 14A. DIRECT R-vs-PYTHON RQ3 VERIFICATION
# ------------------------------------------------------------
#
# Python reference values come from the executed combined
# Python notebook using 30-point non-adaptive GH quadrature.
# R uses lme4 adaptive GH quadrature (nAGQ=25), so tiny
# numerical differences are acceptable.
# ------------------------------------------------------------

python_rq3_reference <- tribble(
  ~language, ~emotion, ~python_beta, ~python_SE, ~python_OR, ~python_CI_low, ~python_CI_high,
  "Russian",  "love",     0.491739, 0.216729, 1.635157, 1.069242, 2.500595,
  "Russian",  "anger",   -0.208584, 0.356461, 0.811733, 0.403634, 1.632446,
  "Russian",  "sadness",  0.242226, 0.240971, 1.274082, 0.794472, 2.043224,
  "Croatian", "love",     0.314412, 0.165240, 1.369454, 0.990585, 1.893228,
  "Croatian", "anger",   -0.334436, 0.257715, 0.715742, 0.431902, 1.186117,
  "Croatian", "sadness",  0.284180, 0.170936, 1.328672, 0.950416, 1.857469
)

rq3_r_vs_python <- rq3_results_r |>
  left_join(
    python_rq3_reference,
    by = c("language", "emotion")
  ) |>
  mutate(
    delta_beta_R_minus_Python = beta - python_beta,
    delta_SE_R_minus_Python = SE - python_SE,
    delta_OR_R_minus_Python = OR - python_OR,
    delta_CI_low_R_minus_Python = CI_low - python_CI_low,
    delta_CI_high_R_minus_Python = CI_high - python_CI_high,

    # Verification thresholds only; these are NOT inferential
    # or scientific significance thresholds.
    beta_close = abs(delta_beta_R_minus_Python) < 0.01,
    OR_close = abs(delta_OR_R_minus_Python) < 0.03,
    implementation_match = beta_close & OR_close
  )

cat("\nR vs Python RQ3 comparison:\n")
print(rq3_r_vs_python)

if (all(rq3_r_vs_python$implementation_match)) {
  cat(
    "\nRQ3 VERIFICATION PASSED: R and Python give substantively",
    "the same emotion coefficient estimates.\n"
  )
} else {
  cat(
    "\nWARNING: at least one RQ3 coefficient differs from Python",
    "more than the numerical verification tolerance.\n"
  )
}


# ------------------------------------------------------------

# 15. PRE-SPECIFIED APPENDIX SENSITIVITY:
#     SINGLE goe_love INSTEAD OF love_cluster
# ------------------------------------------------------------
#
# Primary M1 remains cluster-based.
# This sensitivity asks whether the love-related result survives
# a narrower measurement choice.
# ------------------------------------------------------------

fit_m1_single_love <- function(df) {

  glmer(
    feminine ~
      positive +
      goe_love_z +
      anger_cluster_z +
      sadness_cluster_z +
      category +
      group +
      (1 | review_id),
    data = df,
    family = binomial(link = "logit"),
    nAGQ = N_AGQ,
    control = glmerControl(
      optimizer = "bobyqa",
      optCtrl = list(maxfun = 200000)
    )
  )
}

m1_single_love_ru <- fit_m1_single_love(model_ru)
m1_single_love_hr <- fit_m1_single_love(model_hr)

# RQ2 sensitivity: same M0, alternative M1 with three emotion terms.
rq2_single_love_sensitivity_r <- bind_rows(
  lrt_manual(
    m0_ru,
    m1_single_love_ru,
    "Russian"
  ),
  lrt_manual(
    m0_hr,
    m1_single_love_hr,
    "Croatian"
  )
)

cat("\nRQ2 single-goe_love sensitivity LRT:\n")
print(
  rq2_single_love_sensitivity_r |>
    select(
      language,
      M0_logLik,
      M1_logLik,
      LR_chi2,
      df,
      p_LRT
    )
)


extract_single_love <- function(model, language) {

  coefs <- coef(summary(model))

  beta <- unname(coefs["goe_love_z", "Estimate"])
  se <- unname(coefs["goe_love_z", "Std. Error"])
  z <- unname(coefs["goe_love_z", "z value"])
  p <- unname(coefs["goe_love_z", "Pr(>|z|)"])

  z975 <- qnorm(0.975)

  tibble(
    language = language,
    emotion_measure = "single_goe_love_z",
    term = "goe_love_z",
    beta = beta,
    SE = se,
    OR = exp(beta),
    CI_low = exp(beta - z975 * se),
    CI_high = exp(beta + z975 * se),
    z = z,
    p_Wald = p,
    expected_direction = "feminine",
    expected_OR_relation = "> 1",
    observed_direction = case_when(
      beta > 0 ~ "feminine",
      beta < 0 ~ "masculine",
      TRUE ~ "null"
    ),
    stereotype_consistent = beta > 0,
    CI_entirely_expected_direction =
      exp(beta - z975 * se) > 1
  )
}

rq3_single_love_sensitivity_r <- bind_rows(
  extract_single_love(
    m1_single_love_ru,
    "Russian"
  ),
  extract_single_love(
    m1_single_love_hr,
    "Croatian"
  )
)

cat("\nRQ3 single-goe_love sensitivity:\n")
print(rq3_single_love_sensitivity_r)


# Python reference for this pre-specified sensitivity.
python_single_love_reference <- tribble(
  ~language, ~python_beta, ~python_SE, ~python_OR, ~python_CI_low, ~python_CI_high,
  "Russian",  0.549669, 0.209026, 1.732679, 1.150247, 2.610027,
  "Croatian", 0.343029, 0.165366, 1.409210, 1.019091, 1.948671
)

rq3_single_love_r_vs_python <-
  rq3_single_love_sensitivity_r |>
  left_join(
    python_single_love_reference,
    by = "language"
  ) |>
  mutate(
    delta_beta_R_minus_Python = beta - python_beta,
    delta_OR_R_minus_Python = OR - python_OR,
    implementation_match =
      abs(delta_beta_R_minus_Python) < 0.01 &
      abs(delta_OR_R_minus_Python) < 0.03
  )

cat("\nR vs Python single-goe_love sensitivity comparison:\n")
print(rq3_single_love_r_vs_python)


# ------------------------------------------------------------

# 16. OPTIONAL TRACEABILITY CHECK:
#     ORIGINAL NUMERIC-STARS SPECIFICATION
# ------------------------------------------------------------

fit_m0_stars <- function(df) {

  glmer(
    feminine ~
      stars +
      category +
      group +
      (1 | review_id),
    data = df,
    family = binomial(link = "logit"),
    nAGQ = N_AGQ,
    control = glmerControl(
      optimizer = "bobyqa",
      optCtrl = list(maxfun = 200000)
    )
  )
}

fit_m1_stars <- function(df) {

  glmer(
    feminine ~
      stars +
      love_cluster_z +
      anger_cluster_z +
      sadness_cluster_z +
      category +
      group +
      (1 | review_id),
    data = df,
    family = binomial(link = "logit"),
    nAGQ = N_AGQ,
    control = glmerControl(
      optimizer = "bobyqa",
      optCtrl = list(maxfun = 200000)
    )
  )
}

m0_stars_ru <- fit_m0_stars(model_ru)
m1_stars_ru <- fit_m1_stars(model_ru)

m0_stars_hr <- fit_m0_stars(model_hr)
m1_stars_hr <- fit_m1_stars(model_hr)

numeric_stars_sensitivity <- bind_rows(
  lrt_manual(
    m0_stars_ru,
    m1_stars_ru,
    "Russian"
  ),
  lrt_manual(
    m0_stars_hr,
    m1_stars_hr,
    "Croatian"
  )
)

cat("\nNumeric-stars sensitivity LRT:\n")
print(
  numeric_stars_sensitivity |>
    select(
      language,
      M0_logLik,
      M1_logLik,
      LR_chi2,
      df,
      p_LRT
    )
)


# ------------------------------------------------------------

# 17. SAVE OUTPUTS
# ------------------------------------------------------------

write_csv(
  z_check,
  file.path(
    OUTPUT_DIR,
    "emotion_cluster_zcheck_R.csv"
  )
)

write.csv(
  cluster_correlations,
  file.path(
    OUTPUT_DIR,
    "emotion_cluster_correlations_R.csv"
  ),
  row.names = TRUE
)

write_csv(
  sanity,
  file.path(
    OUTPUT_DIR,
    "sanity_check_group_counts_R.csv"
  )
)

write_csv(
  bind_rows(
    sep_ru$table |>
      mutate(language = "Russian"),
    sep_hr$table |>
      mutate(language = "Croatian")
  ),
  file.path(
    OUTPUT_DIR,
    "category_outcome_separation_check_R.csv"
  )
)

write_csv(
  diagnostics,
  file.path(
    OUTPUT_DIR,
    "rq2_model_diagnostics_R.csv"
  )
)

write_csv(
  rq2_lrt_r,
  file.path(
    OUTPUT_DIR,
    "rq2_M0_vs_M1_LRT_R.csv"
  )
)

write_csv(
  anova_check,
  file.path(
    OUTPUT_DIR,
    "rq2_manual_vs_anova_LRT_check_R.csv"
  )
)

write_csv(
  comparison,
  file.path(
    OUTPUT_DIR,
    "rq2_R_vs_Python_LRT.csv"
  )
)

write_csv(
  m1_emotions_r,
  file.path(
    OUTPUT_DIR,
    "rq2_M1_emotion_coefficients_for_RQ3_R.csv"
  )
)

write_csv(
  rq3_results_r,
  file.path(
    OUTPUT_DIR,
    "rq3_directional_results_R.csv"
  )
)

write_csv(
  rq3_r_vs_python,
  file.path(
    OUTPUT_DIR,
    "rq3_R_vs_Python_coefficients.csv"
  )
)

write_csv(
  rq2_single_love_sensitivity_r,
  file.path(
    OUTPUT_DIR,
    "rq2_single_goe_love_sensitivity_LRT_R.csv"
  )
)

write_csv(
  rq3_single_love_sensitivity_r,
  file.path(
    OUTPUT_DIR,
    "rq3_single_goe_love_sensitivity_R.csv"
  )
)

write_csv(
  rq3_single_love_r_vs_python,
  file.path(
    OUTPUT_DIR,
    "rq3_single_goe_love_R_vs_Python.csv"
  )
)

write_csv(
  numeric_stars_sensitivity,
  file.path(
    OUTPUT_DIR,
    "rq2_numeric_stars_sensitivity_LRT_R.csv"
  )
)

saveRDS(
  m0_ru,
  file.path(
    OUTPUT_DIR,
    "rq2_m0_russian_lme4.rds"
  )
)

saveRDS(
  m1_ru,
  file.path(
    OUTPUT_DIR,
    "rq2_m1_russian_lme4.rds"
  )
)

saveRDS(
  m0_hr,
  file.path(
    OUTPUT_DIR,
    "rq2_m0_croatian_lme4.rds"
  )
)

saveRDS(
  m1_hr,
  file.path(
    OUTPUT_DIR,
    "rq2_m1_croatian_lme4.rds"
  )
)

capture.output(
  sessionInfo(),
  file = file.path(
    OUTPUT_DIR,
    "sessionInfo_R.txt"
  )
)

cat(
  "\nSaved all RQ2 + RQ3 R outputs to:",
  normalizePath(OUTPUT_DIR),
  "\n"
)
