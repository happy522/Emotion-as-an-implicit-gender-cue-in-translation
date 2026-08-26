# ============================================================
# GeBNLP 2026 — RQ4 + RQ5 frequentist GLMM in R (lme4)
# ============================================================
#
# RQ4:
# Do the emotion effects differ across professionals, students,
# GPT-4, Llama, and Mistral?
#
# Primary comparison:
#
# M1:
#   feminine ~ positive + category + group
#              + love_cluster_z + anger_cluster_z + sadness_cluster_z
#              + (1 | review_id)
#
# M2:
#   feminine ~ positive + category
#              + group * (love_cluster_z + anger_cluster_z
#                         + sadness_cluster_z)
#              + (1 | review_id)
#
# M1 vs M2 is a 12-df likelihood-ratio test:
# 3 emotion slopes × 4 non-reference group interactions.
#
# The omnibus LRT answers whether allowing emotion effects to vary
# by translator group improves model fit. Group-specific emotion
# slopes/ORs from M2 are then reported for interpretation.
#
# RQ5:
# Replication across Russian and Croatian.
# We fit the SAME M1/M2 formulas separately in each language and
# place estimates with 95% confidence intervals side by side.
#
# IMPORTANT: RQ5 does NOT test "significant in Russian but not in
# Croatian". Russian and Croatian translations were produced by
# different people, so no cross-language p-value comparison is made.
#
# Existing project decisions retained:
# - 1–2 stars = negative (positive = 0)
# - 4–5 stars = positive (positive = 1)
# - emotion clusters are summed and z-standardized across the
#   196 English source reviews BEFORE expansion to translation rows
# - only goe_* emotion columns are used
# - only exact m/f labels enter the model
# - group reference = professional translators (prof)
# - category reference = beauty
# - musical-instruments is excluded ONLY from the current ML
#   estimation subset because it has zero feminine outcomes after
#   m/f filtering in both languages
#
# Outputs include:
# - RQ4 M1-vs-M2 omnibus LRT
# - M2 group-specific emotion slopes/ORs with Wald 95% CIs
# - M2 all fixed effects
# - convergence / rank / support diagnostics
# - RQ5 side-by-side M1 and M2 estimates
# - RQ5 forest plots
# - numeric-stars sensitivity for the RQ4 omnibus LRT
#
# Required packages:
# install.packages(c(
#   "dplyr", "tidyr", "stringr", "readr", "readxl",
#   "lme4", "tibble", "ggplot2"
# ))
# ============================================================

required_packages <- c(
  "dplyr", "tidyr", "stringr", "readr",
  "readxl", "lme4", "tibble", "ggplot2"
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
library(ggplot2)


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

OUTPUT_DIR <- "rq4_rq5_r_output"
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


# ------------------------------------------------------------
# 9. MODEL SUPPORT COUNTS FOR THE INTERACTION ANALYSIS
# ------------------------------------------------------------

group_support <- bind_rows(
  model_ru |>
    group_by(group) |>
    summarise(
      N = n(),
      F = sum(feminine),
      M = N - F,
      feminine_percent = 100 * mean(feminine),
      n_reviews = n_distinct(review_id),
      .groups = "drop"
    ) |>
    mutate(language = "Russian"),
  model_hr |>
    group_by(group) |>
    summarise(
      N = n(),
      F = sum(feminine),
      M = N - F,
      feminine_percent = 100 * mean(feminine),
      n_reviews = n_distinct(review_id),
      .groups = "drop"
    ) |>
    mutate(language = "Croatian")
) |>
  select(
    language, group, N, M, F,
    feminine_percent, n_reviews
  )

cat("\nGroup support counts in the ML estimation subsets:\n")
print(group_support)

# Every group must retain both outcomes.
stopifnot(all(group_support$F > 0))
stopifnot(all(group_support$M > 0))


# ------------------------------------------------------------
# 10. FIT M1 AND M2 WITH lme4::glmer
# ------------------------------------------------------------

N_AGQ <- 25L

fit_m1 <- function(df) {

  glmer(
    feminine ~
      positive +
      category +
      group +
      love_cluster_z +
      anger_cluster_z +
      sadness_cluster_z +
      (1 | review_id),
    data = df,
    family = binomial(link = "logit"),
    nAGQ = N_AGQ,
    control = glmerControl(
      optimizer = "bobyqa",
      optCtrl = list(maxfun = 300000)
    )
  )
}

fit_m2 <- function(df) {

  glmer(
    feminine ~
      positive +
      category +
      group * (
        love_cluster_z +
        anger_cluster_z +
        sadness_cluster_z
      ) +
      (1 | review_id),
    data = df,
    family = binomial(link = "logit"),
    nAGQ = N_AGQ,
    control = glmerControl(
      optimizer = "bobyqa",
      optCtrl = list(maxfun = 500000)
    )
  )
}

m1_ru <- fit_m1(model_ru)
m2_ru <- fit_m2(model_ru)

m1_hr <- fit_m1(model_hr)
m2_hr <- fit_m2(model_hr)

# Nested model comparisons are only valid on identical observations.
stopifnot(nobs(m1_ru) == nobs(m2_ru))
stopifnot(nobs(m1_hr) == nobs(m2_hr))
stopifnot(nobs(m1_ru) == 607)
stopifnot(nobs(m1_hr) == 613)

cat("\nRussian M2 summary:\n")
print(summary(m2_ru))

cat("\nCroatian M2 summary:\n")
print(summary(m2_hr))


# ------------------------------------------------------------
# 11. DIAGNOSTICS FOR M1 AND M2
# ------------------------------------------------------------

get_random_sd <- function(model) {

  as.data.frame(VarCorr(model)) |>
    filter(grp == "review_id", is.na(var2)) |>
    slice(1) |>
    pull(sdcor)
}

get_max_gradient <- function(model) {

  grad <- model@optinfo$derivs$gradient

  if (is.null(grad)) {
    return(NA_real_)
  }

  max(abs(grad))
}

get_convergence_message <- function(model) {

  msg <- model@optinfo$conv$lme4$messages

  if (is.null(msg)) {
    return(NA_character_)
  }

  paste(msg, collapse = " | ")
}


get_n_reviews <- function(model) {

  flist <- getME(model, "flist")

  if (length(flist) != 1) {
    stop("Expected exactly one grouping factor: review_id.")
  }

  nlevels(flist[[1]])
}

get_design_diagnostics <- function(model) {

  X <- getME(model, "X")
  dropped <- attr(X, "col.dropped")

  tibble(
    fixed_columns = ncol(X),
    fixed_rank = qr(X)$rank,
    rank_deficient = qr(X)$rank < ncol(X),
    condition_number = kappa(X),
    dropped_columns = if (
      is.null(dropped) || length(dropped) == 0
    ) {
      NA_character_
    } else {
      paste(names(dropped), collapse = " | ")
    }
  )
}

model_diagnostic_row <- function(model, language, model_name) {

  design <- get_design_diagnostics(model)

  tibble(
    language = language,
    model = model_name,
    n_obs = length(getME(model, "y")),
    n_reviews = get_n_reviews(model),
    random_intercept_SD = get_random_sd(model),
    singular = isSingular(model, tol = 1e-4),
    convergence_message = get_convergence_message(model),
    max_abs_gradient = get_max_gradient(model),
    fixed_columns = design$fixed_columns,
    fixed_rank = design$fixed_rank,
    rank_deficient = design$rank_deficient,
    condition_number = design$condition_number,
    dropped_columns = design$dropped_columns,
    nAGQ = N_AGQ
  )
}

diagnostics <- bind_rows(
  model_diagnostic_row(m1_ru, "Russian", "M1"),
  model_diagnostic_row(m2_ru, "Russian", "M2"),
  model_diagnostic_row(m1_hr, "Croatian", "M1"),
  model_diagnostic_row(m2_hr, "Croatian", "M2")
)

cat("\nModel diagnostics:\n")
print(diagnostics)

if (any(diagnostics$singular)) {
  warning("At least one M1/M2 fit is singular. Inspect diagnostics before interpretation.")
}

if (any(diagnostics$rank_deficient)) {
  warning("At least one fixed-effect design matrix is rank deficient.")
}

if (any(!is.na(diagnostics$convergence_message))) {
  warning("At least one M1/M2 fit has an lme4 convergence message.")
}


# ------------------------------------------------------------
# 12. RQ4: OMNIBUS M1-vs-M2 LIKELIHOOD-RATIO TEST
# ------------------------------------------------------------

lrt_manual <- function(m1, m2, language) {

  ll1_obj <- logLik(m1)
  ll2_obj <- logLik(m2)

  ll1 <- as.numeric(ll1_obj)
  ll2 <- as.numeric(ll2_obj)

  df1 <- attr(ll1_obj, "df")
  df2 <- attr(ll2_obj, "df")
  df_added <- df2 - df1

  lr <- 2 * (ll2 - ll1)

  tibble(
    language = language,
    M1_logLik = ll1,
    M2_logLik = ll2,
    LR_chi2 = lr,
    df = df_added,
    p_LRT = pchisq(
      lr,
      df = df_added,
      lower.tail = FALSE
    ),
    M1_random_intercept_SD = get_random_sd(m1),
    M2_random_intercept_SD = get_random_sd(m2),
    n_obs = nobs(m2),
    n_reviews = get_n_reviews(m2),
    nAGQ = N_AGQ
  )
}

rq4_lrt <- bind_rows(
  lrt_manual(m1_ru, m2_ru, "Russian"),
  lrt_manual(m1_hr, m2_hr, "Croatian")
)

cat("\nRQ4 omnibus M1-vs-M2 LRT:\n")
print(rq4_lrt)

# M2 adds 3 × (5 - 1) = 12 interaction coefficients.
stopifnot(all(rq4_lrt$df == 12))


# ------------------------------------------------------------
# 13. VERIFY THE RQ4 LRT WITH lme4::anova()
# ------------------------------------------------------------

anova_ru <- anova(m1_ru, m2_ru, test = "Chisq")
anova_hr <- anova(m1_hr, m2_hr, test = "Chisq")

anova_check <- tibble(
  language = c("Russian", "Croatian"),
  LR_manual = rq4_lrt$LR_chi2,
  p_manual = rq4_lrt$p_LRT,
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

cat("\nManual RQ4 LRT vs lme4::anova verification:\n")
print(anova_check)

stopifnot(all(anova_check$abs_delta_LR < 1e-8))
stopifnot(all(anova_check$abs_delta_p < 1e-10))


# ------------------------------------------------------------
# 14. EXTRACT ALL M2 FIXED EFFECTS
# ------------------------------------------------------------

extract_fixed_effects <- function(model, language, model_name) {

  coefs <- coef(summary(model))
  beta <- coefs[, "Estimate"]
  se <- coefs[, "Std. Error"]
  z975 <- qnorm(0.975)

  tibble(
    language = language,
    model = model_name,
    term = rownames(coefs),
    beta = as.numeric(beta),
    SE = as.numeric(se),
    OR = exp(beta),
    CI_low = exp(beta - z975 * se),
    CI_high = exp(beta + z975 * se),
    z = as.numeric(coefs[, "z value"]),
    p_Wald = as.numeric(coefs[, "Pr(>|z|)"])
  )
}

m2_fixed_effects <- bind_rows(
  extract_fixed_effects(m2_ru, "Russian", "M2"),
  extract_fixed_effects(m2_hr, "Croatian", "M2")
)


# ------------------------------------------------------------
# 15. RQ4: GROUP-SPECIFIC EMOTION SLOPES FROM M2
# ------------------------------------------------------------
#
# With professional translators as the group reference:
# - the raw emotion coefficient is the professional slope
# - for another group, the slope is:
#       emotion main effect + emotion:group interaction
#
# Rather than relying on exact coefficient-name ordering, we use
# a model-matrix contrast. This also gives the correct covariance
# for the sum and therefore the correct Wald SE/CI.
# ------------------------------------------------------------

EMOTION_TERMS <- c(
  "love_cluster_z",
  "anger_cluster_z",
  "sadness_cluster_z"
)

EMOTION_LABELS <- c(
  love_cluster_z = "love",
  anger_cluster_z = "anger",
  sadness_cluster_z = "sadness"
)

extract_group_specific_slopes <- function(model, language) {

  beta <- fixef(model)
  V <- as.matrix(vcov(model))

  mf <- model.frame(model)

  group_levels <- levels(mf$group)
  category_levels <- levels(mf$category)

  # Fixed-effects formula only.
  fixed_formula <- lme4::nobars(formula(model))
  fixed_terms <- delete.response(terms(fixed_formula))

  model_contrasts <- attr(
    getME(model, "X"),
    "contrasts"
  )

  z975 <- qnorm(0.975)

  rows <- list()
  k <- 1L

  for (g in group_levels) {

    for (emotion in EMOTION_TERMS) {

      nd0 <- data.frame(
        positive = 0,
        category = factor(
          category_levels[1],
          levels = category_levels
        ),
        group = factor(
          g,
          levels = group_levels
        ),
        love_cluster_z = 0,
        anger_cluster_z = 0,
        sadness_cluster_z = 0
      )

      nd1 <- nd0
      nd1[[emotion]] <- 1

      X0 <- model.matrix(
        fixed_terms,
        data = nd0,
        contrasts.arg = model_contrasts
      )

      X1 <- model.matrix(
        fixed_terms,
        data = nd1,
        contrasts.arg = model_contrasts
      )

      # Align explicitly to fixef() names.
      contrast <- (
        X1[1, names(beta), drop = TRUE] -
        X0[1, names(beta), drop = TRUE]
      )

      estimate <- sum(contrast * beta)

      variance <- as.numeric(
        t(contrast) %*% V %*% contrast
      )

      # Protect against tiny negative round-off.
      variance <- max(variance, 0)
      se <- sqrt(variance)

      rows[[k]] <- tibble(
        language = language,
        group = as.character(g),
        emotion = unname(EMOTION_LABELS[emotion]),
        emotion_term = emotion,
        beta = estimate,
        SE = se,
        OR = exp(estimate),
        CI_low = exp(estimate - z975 * se),
        CI_high = exp(estimate + z975 * se)
      )

      k <- k + 1L
    }
  }

  bind_rows(rows)
}

rq4_group_slopes <- bind_rows(
  extract_group_specific_slopes(
    m2_ru,
    "Russian"
  ),
  extract_group_specific_slopes(
    m2_hr,
    "Croatian"
  )
) |>
  mutate(
    group = factor(
      group,
      levels = GROUP_ORDER
    ),
    emotion = factor(
      emotion,
      levels = c("love", "anger", "sadness")
    )
  ) |>
  arrange(language, emotion, group)

cat("\nRQ4 group-specific emotion slopes from M2:\n")
print(rq4_group_slopes)


# ------------------------------------------------------------
# 16. SANITY CHECK FOR THE PROFESSIONAL-TRANSLATOR SLOPES
# ------------------------------------------------------------
#
# Because prof is the reference group, its M2 group-specific slopes
# must equal the three M2 main emotion coefficients.
# ------------------------------------------------------------

check_reference_group <- function(model, slopes, lang_name) {

  beta_model <- fixef(model)

  expected <- tibble(
    emotion = factor(
      c("love", "anger", "sadness"),
      levels = c("love", "anger", "sadness")
    ),
    model_beta = c(
      unname(beta_model["love_cluster_z"]),
      unname(beta_model["anger_cluster_z"]),
      unname(beta_model["sadness_cluster_z"])
    )
  )

  slopes |>
    filter(
      .data$language == lang_name,
      as.character(.data$group) == "prof"
    ) |>
    left_join(
      expected,
      by = "emotion"
    ) |>
    mutate(
      abs_difference = abs(.data$beta - .data$model_beta)
    )
}

ref_check <- bind_rows(
  check_reference_group(
    m2_ru,
    rq4_group_slopes,
    "Russian"
  ),
  check_reference_group(
    m2_hr,
    rq4_group_slopes,
    "Croatian"
  )
)

cat("\nReference-group slope verification:\n")
print(ref_check)

stopifnot(all(ref_check$abs_difference < 1e-10))


# ------------------------------------------------------------
# 17. RQ5: OVERALL M1 EMOTION ESTIMATES SIDE BY SIDE
# ------------------------------------------------------------
#
# M1 has no emotion × group interactions, so each emotion has one
# adjusted slope per language. These are useful for the cleanest
# Russian-vs-Croatian replication display.
#
# We deliberately do NOT calculate a cross-language p-value.
# ------------------------------------------------------------

extract_m1_emotions <- function(model, language) {

  coefs <- coef(summary(model))
  z975 <- qnorm(0.975)

  rows <- lapply(
    EMOTION_TERMS,
    function(term) {

      beta <- unname(coefs[term, "Estimate"])
      se <- unname(coefs[term, "Std. Error"])

      tibble(
        language = language,
        emotion = unname(EMOTION_LABELS[term]),
        emotion_term = term,
        beta = beta,
        SE = se,
        OR = exp(beta),
        CI_low = exp(beta - z975 * se),
        CI_high = exp(beta + z975 * se)
      )
    }
  )

  bind_rows(rows)
}

rq5_m1_long <- bind_rows(
  extract_m1_emotions(m1_ru, "Russian"),
  extract_m1_emotions(m1_hr, "Croatian")
) |>
  mutate(
    emotion = factor(
      emotion,
      levels = c("love", "anger", "sadness")
    )
  ) |>
  arrange(emotion, language)

rq5_m1_side_by_side <- rq5_m1_long |>
  mutate(
    language = if_else(
      language == "Russian",
      "RU",
      "HR"
    )
  ) |>
  select(
    emotion,
    language,
    beta,
    SE,
    OR,
    CI_low,
    CI_high
  ) |>
  pivot_wider(
    names_from = language,
    values_from = c(
      beta,
      SE,
      OR,
      CI_low,
      CI_high
    ),
    names_glue = "{language}_{.value}"
  ) |>
  arrange(emotion)

cat("\nRQ5 M1 Russian/Croatian estimates side by side:\n")
print(rq5_m1_side_by_side)


# ------------------------------------------------------------
# 18. RQ5: M2 GROUP-SPECIFIC ESTIMATES SIDE BY SIDE
# ------------------------------------------------------------

rq5_m2_side_by_side <- rq4_group_slopes |>
  mutate(
    language = if_else(
      language == "Russian",
      "RU",
      "HR"
    ),
    group = as.character(group),
    emotion = as.character(emotion)
  ) |>
  select(
    emotion,
    group,
    language,
    beta,
    SE,
    OR,
    CI_low,
    CI_high
  ) |>
  pivot_wider(
    names_from = language,
    values_from = c(
      beta,
      SE,
      OR,
      CI_low,
      CI_high
    ),
    names_glue = "{language}_{.value}"
  ) |>
  mutate(
    group = factor(
      group,
      levels = GROUP_ORDER
    ),
    emotion = factor(
      emotion,
      levels = c("love", "anger", "sadness")
    )
  ) |>
  arrange(emotion, group)

cat("\nRQ5 M2 group-specific Russian/Croatian estimates side by side:\n")
print(rq5_m2_side_by_side)


# ------------------------------------------------------------
# 19. RQ5 FOREST PLOT — M1 OVERALL EMOTION ESTIMATES
# ------------------------------------------------------------

p_m1 <- ggplot(
  rq5_m1_long,
  aes(
    x = emotion,
    y = OR,
    ymin = CI_low,
    ymax = CI_high,
    shape = language,
    group = language
  )
) +
  geom_hline(
    yintercept = 1,
    linetype = 2
  ) +
  geom_pointrange(
    position = position_dodge(width = 0.45)
  ) +
  scale_y_log10() +
  coord_flip() +
  labs(
    title = "RQ5: emotion effects in Russian and Croatian (M1)",
    x = NULL,
    y = "Odds ratio for feminine assignment (log scale)",
    shape = "Language"
  ) +
  theme_minimal(base_size = 11)

ggsave(
  filename = file.path(
    OUTPUT_DIR,
    "rq5_forest_M1_emotions_R.png"
  ),
  plot = p_m1,
  width = 7.5,
  height = 4.5,
  dpi = 300
)


# ------------------------------------------------------------
# 20. RQ5 FOREST PLOT — M2 GROUP-SPECIFIC EMOTION ESTIMATES
# ------------------------------------------------------------

p_m2 <- ggplot(
  rq4_group_slopes,
  aes(
    x = group,
    y = OR,
    ymin = CI_low,
    ymax = CI_high,
    shape = language,
    group = language
  )
) +
  geom_hline(
    yintercept = 1,
    linetype = 2
  ) +
  geom_pointrange(
    position = position_dodge(width = 0.50)
  ) +
  scale_y_log10() +
  coord_flip() +
  facet_wrap(
    ~ emotion,
    ncol = 1,
    scales = "free_y"
  ) +
  labs(
    title = "RQ5: group-specific emotion effects in Russian and Croatian (M2)",
    x = NULL,
    y = "Odds ratio for feminine assignment (log scale)",
    shape = "Language"
  ) +
  theme_minimal(base_size = 10)

ggsave(
  filename = file.path(
    OUTPUT_DIR,
    "rq5_forest_M2_group_specific_R.png"
  ),
  plot = p_m2,
  width = 8.5,
  height = 10,
  dpi = 300
)


# ------------------------------------------------------------
# 21. NUMERIC-STARS SENSITIVITY FOR RQ4
# ------------------------------------------------------------
#
# This retains the originally written stars-as-numeric specification
# as a traceability/sensitivity analysis. It is NOT the primary model.
# ------------------------------------------------------------

fit_m1_stars <- function(df) {

  glmer(
    feminine ~
      stars +
      category +
      group +
      love_cluster_z +
      anger_cluster_z +
      sadness_cluster_z +
      (1 | review_id),
    data = df,
    family = binomial(link = "logit"),
    nAGQ = N_AGQ,
    control = glmerControl(
      optimizer = "bobyqa",
      optCtrl = list(maxfun = 300000)
    )
  )
}

fit_m2_stars <- function(df) {

  glmer(
    feminine ~
      stars +
      category +
      group * (
        love_cluster_z +
        anger_cluster_z +
        sadness_cluster_z
      ) +
      (1 | review_id),
    data = df,
    family = binomial(link = "logit"),
    nAGQ = N_AGQ,
    control = glmerControl(
      optimizer = "bobyqa",
      optCtrl = list(maxfun = 500000)
    )
  )
}

m1_stars_ru <- fit_m1_stars(model_ru)
m2_stars_ru <- fit_m2_stars(model_ru)

m1_stars_hr <- fit_m1_stars(model_hr)
m2_stars_hr <- fit_m2_stars(model_hr)

rq4_numeric_stars_sensitivity <- bind_rows(
  lrt_manual(
    m1_stars_ru,
    m2_stars_ru,
    "Russian"
  ),
  lrt_manual(
    m1_stars_hr,
    m2_stars_hr,
    "Croatian"
  )
)

cat("\nRQ4 numeric-stars sensitivity LRT:\n")
print(
  rq4_numeric_stars_sensitivity |>
    select(
      language,
      M1_logLik,
      M2_logLik,
      LR_chi2,
      df,
      p_LRT
    )
)

stopifnot(all(rq4_numeric_stars_sensitivity$df == 12))


# ------------------------------------------------------------
# 22. SAVE OUTPUTS
# ------------------------------------------------------------

write_csv(
  group_support,
  file.path(
    OUTPUT_DIR,
    "rq4_group_support_counts_R.csv"
  )
)

write_csv(
  diagnostics,
  file.path(
    OUTPUT_DIR,
    "rq4_model_diagnostics_R.csv"
  )
)

write_csv(
  rq4_lrt,
  file.path(
    OUTPUT_DIR,
    "rq4_M1_vs_M2_LRT_R.csv"
  )
)

write_csv(
  anova_check,
  file.path(
    OUTPUT_DIR,
    "rq4_manual_vs_anova_LRT_check_R.csv"
  )
)

write_csv(
  m2_fixed_effects,
  file.path(
    OUTPUT_DIR,
    "rq4_M2_all_fixed_effects_R.csv"
  )
)

write_csv(
  rq4_group_slopes |>
    mutate(
      group = as.character(group),
      emotion = as.character(emotion)
    ),
  file.path(
    OUTPUT_DIR,
    "rq4_group_specific_emotion_slopes_R.csv"
  )
)

write_csv(
  ref_check |>
    mutate(
      group = as.character(group),
      emotion = as.character(emotion)
    ),
  file.path(
    OUTPUT_DIR,
    "rq4_reference_group_slope_check_R.csv"
  )
)

write_csv(
  rq5_m1_long |>
    mutate(
      emotion = as.character(emotion)
    ),
  file.path(
    OUTPUT_DIR,
    "rq5_M1_emotion_language_comparison_long_R.csv"
  )
)

write_csv(
  rq5_m1_side_by_side |>
    mutate(
      emotion = as.character(emotion)
    ),
  file.path(
    OUTPUT_DIR,
    "rq5_M1_emotion_language_comparison_side_by_side_R.csv"
  )
)

write_csv(
  rq5_m2_side_by_side |>
    mutate(
      group = as.character(group),
      emotion = as.character(emotion)
    ),
  file.path(
    OUTPUT_DIR,
    "rq5_M2_group_specific_language_comparison_R.csv"
  )
)

write_csv(
  rq4_numeric_stars_sensitivity,
  file.path(
    OUTPUT_DIR,
    "rq4_numeric_stars_sensitivity_LRT_R.csv"
  )
)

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

saveRDS(
  m1_ru,
  file.path(
    OUTPUT_DIR,
    "rq4_m1_russian_lme4.rds"
  )
)

saveRDS(
  m2_ru,
  file.path(
    OUTPUT_DIR,
    "rq4_m2_russian_lme4.rds"
  )
)

saveRDS(
  m1_hr,
  file.path(
    OUTPUT_DIR,
    "rq4_m1_croatian_lme4.rds"
  )
)

saveRDS(
  m2_hr,
  file.path(
    OUTPUT_DIR,
    "rq4_m2_croatian_lme4.rds"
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
  "\nSaved all RQ4/RQ5 outputs to:",
  normalizePath(OUTPUT_DIR),
  "\n"
)

cat(
  "\nPRIMARY RQ4 FILE:",
  file.path(OUTPUT_DIR, "rq4_M1_vs_M2_LRT_R.csv"),
  "\n"
)

cat(
  "PRIMARY RQ4 INTERPRETATION FILE:",
  file.path(OUTPUT_DIR, "rq4_group_specific_emotion_slopes_R.csv"),
  "\n"
)

cat(
  "PRIMARY RQ5 FILE:",
  file.path(OUTPUT_DIR, "rq5_M2_group_specific_language_comparison_R.csv"),
  "\n"
)
