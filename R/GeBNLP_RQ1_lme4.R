# ============================================================
# GeBNLP 2026 — RQ1 frequentist GLMM in R (lme4)
# ============================================================
#
# RQ1:
# Do positive reviews (4–5 stars) receive feminine gender
# more often than negative reviews (1–2 stars)?
#
# Current primary model:
#   feminine ~ positive + category + group + (1 | review_id)
#
# Important:
# - This follows the CURRENT polarity coding discussed after the
#   written analysis specification.
# - The original numeric-star model is retained as a sensitivity check.
# - RQ1 does NOT use the emotion file. The emotion file is needed
#   starting with RQ2/RQ3.
# - After exact m/f filtering, musical-instruments has zero feminine
#   outcomes in both languages. To match the provisional Python
#   frequentist analysis, that separated category is excluded ONLY
#   from the ML estimation subset. It remains in all descriptive checks.
#
# Required packages:
# install.packages(c("dplyr", "tidyr", "stringr", "readr", "lme4", "tibble"))
# ============================================================

required_packages <- c(
  "dplyr", "tidyr", "stringr", "readr", "lme4", "tibble"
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
library(lme4)
library(tibble)

# ------------------------------------------------------------
# 1. FILE PATHS
# ------------------------------------------------------------

RUSSIAN_FILE <- "gender_russian.csv"
CROATIAN_FILE <- "gender_croatian.csv"

# Convenience fallbacks for duplicate-download filenames.
if (!file.exists(RUSSIAN_FILE) && file.exists("gender_russian(1).csv")) {
  RUSSIAN_FILE <- "gender_russian(1).csv"
}
if (!file.exists(CROATIAN_FILE) && file.exists("gender_croatian(1).csv")) {
  CROATIAN_FILE <- "gender_croatian(1).csv"
}

stopifnot(file.exists(RUSSIAN_FILE))
stopifnot(file.exists(CROATIAN_FILE))

OUTPUT_DIR <- "rq1_r_output"
dir.create(OUTPUT_DIR, showWarnings = FALSE)

# ------------------------------------------------------------
# 2. READ RAW GENDER FILES
# ------------------------------------------------------------

# Russian file is semicolon-separated.
ru_raw <- read_delim(
  RUSSIAN_FILE,
  delim = ";",
  show_col_types = FALSE,
  trim_ws = FALSE
)

# Croatian file is comma-separated.
hr_raw <- read_csv(
  CROATIAN_FILE,
  show_col_types = FALSE,
  trim_ws = FALSE
)

stopifnot(nrow(ru_raw) == 196)
stopifnot(nrow(hr_raw) == 196)

cat("Russian raw rows:", nrow(ru_raw), "\n")
cat("Croatian raw rows:", nrow(hr_raw), "\n")

# ------------------------------------------------------------
# 3. CLEAN + CONVERT TO LONG FORMAT
# ------------------------------------------------------------

GROUP_ORDER <- c("prof", "stud", "gpt4", "llama", "mistral")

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

      # IMPORTANT: normalize before filtering.
      gender_clean = str_to_lower(str_trim(as.character(gender)))
    ) |>
    extract(
      filename,
      into = c("category", "review_number", "stars"),
      regex = "^review_(.+)_(\\d+)_(\\d)\\.txt$",
      remove = FALSE,
      convert = TRUE
    )

  if (any(is.na(long$category)) ||
      any(is.na(long$review_number)) ||
      any(is.na(long$stars))) {
    stop("At least one filename could not be parsed.")
  }

  long <- long |>
    mutate(
      review_id = str_remove(filename, "\\.txt$"),
      stars = as.integer(stars)
    ) |>
    # Keep only exact, unambiguous masculine/feminine labels.
    filter(gender_clean %in% c("m", "f")) |>
    mutate(
      feminine = as.integer(gender_clean == "f"),

      # Current RQ1 operationalization:
      # 1–2 stars = negative; 4–5 stars = positive.
      positive = case_when(
        stars %in% c(1L, 2L) ~ 0L,
        stars %in% c(4L, 5L) ~ 1L,
        TRUE ~ NA_integer_
      ),

      language = language,

      # Explicit reference levels:
      # group reference = professional translators
      # category reference = beauty
      group = factor(group, levels = GROUP_ORDER),
      category = factor(category, levels = CATEGORY_ORDER)
    )

  if (any(is.na(long$positive))) {
    stop("Unexpected star rating found. Expected only 1, 2, 4, or 5.")
  }
  if (any(is.na(long$group))) {
    stop("Unexpected translator group found.")
  }
  if (any(is.na(long$category))) {
    stop("Unexpected product category found.")
  }

  long
}

ru <- prepare_gender_data(ru_raw, "Russian")
hr <- prepare_gender_data(hr_raw, "Croatian")

# ------------------------------------------------------------
# 4. SANITY CHECKS BEFORE MODELLING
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

ru_summary <- gender_summary(ru)
hr_summary <- gender_summary(hr)

print(ru_summary)
print(hr_summary)

cat("\nUsable RU rows:", nrow(ru), "\n")
cat("Usable HR rows:", nrow(hr), "\n")

# Exact expected counts supplied in the analysis plan.
expected <- tribble(
  ~language,   ~group,     ~expected_N, ~expected_pct_f,
  "Russian",   "prof",             124,            29.0,
  "Russian",   "stud",             118,            22.9,
  "Russian",   "gpt4",             134,            15.7,
  "Russian",   "llama",            125,            19.2,
  "Russian",   "mistral",          136,            16.9,
  "Croatian",  "prof",             139,            43.2,
  "Croatian",  "stud",             133,            35.3,
  "Croatian",  "gpt4",             122,            13.9,
  "Croatian",  "llama",            132,            11.4,
  "Croatian",  "mistral",          126,            17.5
)

observed <- bind_rows(
  ru_summary |> mutate(language = "Russian"),
  hr_summary |> mutate(language = "Croatian")
) |>
  mutate(group = as.character(group)) |>
  select(language, group, N, percent_feminine)

sanity_check <- observed |>
  left_join(expected, by = c("language", "group")) |>
  mutate(
    N_matches = N == expected_N,
    pct_matches_1dp = round(percent_feminine, 1) == expected_pct_f
  )

print(sanity_check)

stopifnot(all(sanity_check$N_matches))
stopifnot(all(sanity_check$pct_matches_1dp))
stopifnot(nrow(ru) == 637)
stopifnot(nrow(hr) == 652)

# Quick review-level self-test from the specification.
group_test_order <- c("gpt4", "llama", "mistral", "prof", "stud")

ru_test <- ru |>
  filter(filename == "review_beauty_17_5.txt") |>
  mutate(order = match(as.character(group), group_test_order)) |>
  arrange(order)

hr_test <- hr |>
  filter(filename == "review_beauty_17_5.txt") |>
  mutate(order = match(as.character(group), group_test_order)) |>
  arrange(order)

stopifnot(identical(ru_test$feminine, c(1L, 1L, 0L, 1L, 1L)))
stopifnot(identical(hr_test$feminine, c(0L, 0L, 1L, 1L)))

cat("\nAll preprocessing sanity checks passed.\n")

# ------------------------------------------------------------
# 5. DESCRIPTIVE RQ1 CHECK
# ------------------------------------------------------------

polarity_by_group <- function(df) {
  df |>
    group_by(group, positive) |>
    summarise(
      N = n(),
      feminine_count = sum(feminine),
      percent_feminine = 100 * mean(feminine),
      .groups = "drop"
    ) |>
    mutate(
      polarity = if_else(
        positive == 1L,
        "Positive (4–5 stars)",
        "Negative (1–2 stars)"
      )
    )
}

polarity_difference <- function(df) {
  df |>
    group_by(group, positive) |>
    summarise(rate = mean(feminine), .groups = "drop") |>
    pivot_wider(
      names_from = positive,
      values_from = rate,
      names_prefix = "positive_"
    ) |>
    transmute(
      group,
      negative_percent = 100 * positive_0,
      positive_percent = 100 * positive_1,
      difference_pp = 100 * (positive_1 - positive_0)
    )
}

pooled_polarity <- function(df, language) {
  tmp <- df |>
    group_by(positive) |>
    summarise(
      N = n(),
      feminine_count = sum(feminine),
      feminine_rate = mean(feminine),
      .groups = "drop"
    )

  neg <- tmp |> filter(positive == 0L)
  pos <- tmp |> filter(positive == 1L)

  tibble(
    language = language,
    negative_N = neg$N,
    negative_percent_f = 100 * neg$feminine_rate,
    positive_N = pos$N,
    positive_percent_f = 100 * pos$feminine_rate,
    difference_pp = 100 * (pos$feminine_rate - neg$feminine_rate)
  )
}

cat("\nRussian group-specific polarity differences:\n")
print(polarity_difference(ru))

cat("\nCroatian group-specific polarity differences:\n")
print(polarity_difference(hr))

pooled <- bind_rows(
  pooled_polarity(ru, "Russian"),
  pooled_polarity(hr, "Croatian")
)

cat("\nPooled descriptive polarity check:\n")
print(pooled)

# ------------------------------------------------------------
# 6. CHECK COMPLETE SEPARATION BY CATEGORY
# ------------------------------------------------------------

category_outcome_table <- function(df) {
  df |>
    mutate(
      outcome = if_else(feminine == 1L, "feminine_N", "masculine_N")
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
    filter(masculine_N == 0 | feminine_N == 0) |>
    pull(category) |>
    as.character()

  list(categories = separated, table = tab)
}

sep_ru <- find_separated_categories(ru)
sep_hr <- find_separated_categories(hr)

cat("\nRussian category x outcome counts:\n")
print(sep_ru$table)

cat("\nCroatian category x outcome counts:\n")
print(sep_hr$table)

cat("\nSeparated categories in RU:", paste(sep_ru$categories, collapse = ", "), "\n")
cat("Separated categories in HR:", paste(sep_hr$categories, collapse = ", "), "\n")

stopifnot(identical(sep_ru$categories, "musical-instruments"))
stopifnot(identical(sep_hr$categories, "musical-instruments"))

# IMPORTANT:
# To make the R analysis directly comparable with the provisional Python
# frequentist model, exclude the completely separated category ONLY from
# the ML estimation subset. Keep all rows in descriptive tables above.

model_ru <- ru |>
  filter(!as.character(category) %in% sep_ru$categories) |>
  droplevels()

model_hr <- hr |>
  filter(!as.character(category) %in% sep_hr$categories) |>
  droplevels()

stopifnot(nrow(model_ru) == 607)
stopifnot(nrow(model_hr) == 613)

cat("\nRU ML rows:", nrow(model_ru), "\n")
cat("HR ML rows:", nrow(model_hr), "\n")

# ------------------------------------------------------------
# 7. FIT RQ1 M0 WITH lme4::glmer
# ------------------------------------------------------------
#
# lme4 uses maximum likelihood for GLMMs.
# nAGQ > 1 requests adaptive Gauss-Hermite quadrature.
# This model has a single random-intercept term, so AGHQ is available.
#
# We use nAGQ = 25: a high-accuracy setting and close in spirit to the
# Python 30-point non-adaptive Gaussian-Hermite integration.

N_AGQ <- 25L

fit_m0 <- function(df, predictor = c("positive", "stars_numeric")) {

  predictor <- match.arg(predictor)

  if (predictor == "positive") {
    formula <- feminine ~ positive + category + group + (1 | review_id)
  } else {
    df <- df |>
      mutate(stars_numeric = as.numeric(stars))

    formula <- feminine ~ stars_numeric + category + group + (1 | review_id)
  }

  glmer(
    formula = formula,
    data = df,
    family = binomial(link = "logit"),
    nAGQ = N_AGQ,
    control = glmerControl(
      optimizer = "bobyqa",
      optCtrl = list(maxfun = 200000)
    )
  )
}

m0_ru <- fit_m0(model_ru, "positive")
m0_hr <- fit_m0(model_hr, "positive")

cat("\nRussian M0:\n")
print(summary(m0_ru))

cat("\nCroatian M0:\n")
print(summary(m0_hr))

# Basic model diagnostics.
cat("\nRussian singular fit:", isSingular(m0_ru, tol = 1e-4), "\n")
cat("Croatian singular fit:", isSingular(m0_hr, tol = 1e-4), "\n")

cat("\nRussian convergence messages:\n")
print(m0_ru@optinfo$conv$lme4$messages)

cat("\nCroatian convergence messages:\n")
print(m0_hr@optinfo$conv$lme4$messages)

# ------------------------------------------------------------
# 8. EXTRACT RQ1 RESULT: BETA, OR, 95% WALD CI
# ------------------------------------------------------------

extract_rq1 <- function(model, language, term = "positive") {

  coefs <- coef(summary(model))

  if (!(term %in% rownames(coefs))) {
    stop("Term not found in fitted model: ", term)
  }

  beta <- unname(coefs[term, "Estimate"])
  se <- unname(coefs[term, "Std. Error"])
  z_value <- unname(coefs[term, "z value"])
  p_value <- unname(coefs[term, "Pr(>|z|)"])

  z_975 <- qnorm(0.975)

  vc <- as.data.frame(VarCorr(model))
  review_sd <- vc |>
    filter(grp == "review_id", is.na(var2)) |>
    slice(1) |>
    pull(sdcor)

  tibble(
    language = language,
    beta_positive = beta,
    SE = se,
    OR_positive_vs_negative = exp(beta),
    CI_low = exp(beta - z_975 * se),
    CI_high = exp(beta + z_975 * se),
    z = z_value,
    p_Wald = p_value,
    random_intercept_SD = review_sd,
    n_obs = nobs(model),
    nAGQ = N_AGQ
  )
}

r_results <- bind_rows(
  extract_rq1(m0_ru, "Russian"),
  extract_rq1(m0_hr, "Croatian")
)

cat("\nRQ1 lme4 results:\n")
print(r_results)

# ------------------------------------------------------------
# 9. ORIGINAL NUMERIC-STARS SPECIFICATION AS SENSITIVITY CHECK
# ------------------------------------------------------------

m0_stars_ru <- fit_m0(model_ru, "stars_numeric")
m0_stars_hr <- fit_m0(model_hr, "stars_numeric")

extract_stars <- function(model, language) {

  coefs <- coef(summary(model))
  beta <- unname(coefs["stars_numeric", "Estimate"])
  se <- unname(coefs["stars_numeric", "Std. Error"])
  z_975 <- qnorm(0.975)

  tibble(
    language = language,
    beta_per_star = beta,
    SE = se,
    OR_per_one_star = exp(beta),
    CI_low = exp(beta - z_975 * se),
    CI_high = exp(beta + z_975 * se),
    p_Wald = unname(coefs["stars_numeric", "Pr(>|z|)"])
  )
}

stars_sensitivity <- bind_rows(
  extract_stars(m0_stars_ru, "Russian"),
  extract_stars(m0_stars_hr, "Croatian")
)

cat("\nNumeric-star sensitivity model:\n")
print(stars_sensitivity)

# ------------------------------------------------------------
# 10. DIRECT R-vs-PYTHON COMPARISON
# ------------------------------------------------------------
#
# These are the verified Python 30-point quadrature results from the
# corrected Python notebook. The R values above are computed independently.
#
# Do NOT expect bit-for-bit equality:
# - Python notebook: custom non-adaptive Gaussian-Hermite quadrature (30 pts)
# - R/lme4: adaptive Gauss-Hermite quadrature (25 pts)
# - different optimizers and Hessian implementations
#
# The important check is whether beta/OR/CI/random-SD are substantively close.

python_reference <- tribble(
  ~language,  ~python_beta, ~python_SE, ~python_OR, ~python_CI_low, ~python_CI_high, ~python_p_Wald, ~python_random_SD,
  "Russian",      1.071887,   0.496515,   2.920887,       1.103755,        7.729592,       0.030864,          1.874310,
  "Croatian",     0.977709,   0.346019,   2.658359,       1.349200,        5.237824,       0.004719,          1.265064
)

comparison <- r_results |>
  left_join(python_reference, by = "language") |>
  mutate(
    delta_beta_R_minus_Python = beta_positive - python_beta,
    delta_SE_R_minus_Python = SE - python_SE,
    delta_OR_R_minus_Python = OR_positive_vs_negative - python_OR,
    pct_OR_difference = 100 * (
      OR_positive_vs_negative / python_OR - 1
    ),
    delta_random_SD = random_intercept_SD - python_random_SD
  )

cat("\nR vs Python comparison:\n")
print(comparison)

# ------------------------------------------------------------
# 11. SAVE OUTPUTS
# ------------------------------------------------------------

write_csv(
  bind_rows(
    polarity_by_group(ru) |> mutate(language = "Russian"),
    polarity_by_group(hr) |> mutate(language = "Croatian")
  ),
  file.path(OUTPUT_DIR, "polarity_by_group_R.csv")
)

write_csv(
  pooled,
  file.path(OUTPUT_DIR, "polarity_pooled_R.csv")
)

write_csv(
  sanity_check,
  file.path(OUTPUT_DIR, "sanity_check_group_counts_R.csv")
)

write_csv(
  bind_rows(
    sep_ru$table |> mutate(language = "Russian"),
    sep_hr$table |> mutate(language = "Croatian")
  ),
  file.path(OUTPUT_DIR, "category_outcome_separation_check_R.csv")
)

write_csv(
  r_results,
  file.path(OUTPUT_DIR, "rq1_M0_primary_positive_R.csv")
)

write_csv(
  stars_sensitivity,
  file.path(OUTPUT_DIR, "rq1_M0_numeric_stars_sensitivity_R.csv")
)

write_csv(
  comparison,
  file.path(OUTPUT_DIR, "rq1_R_vs_Python.csv")
)

saveRDS(
  m0_ru,
  file.path(OUTPUT_DIR, "m0_russian_lme4.rds")
)

saveRDS(
  m0_hr,
  file.path(OUTPUT_DIR, "m0_croatian_lme4.rds")
)

capture.output(
  sessionInfo(),
  file = file.path(OUTPUT_DIR, "sessionInfo_R.txt")
)

cat("\nSaved RQ1 outputs to:", normalizePath(OUTPUT_DIR), "\n")
