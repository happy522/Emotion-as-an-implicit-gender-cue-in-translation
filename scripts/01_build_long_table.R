## 01_build_long_table.R
## Reads the three raw files, builds the analysis-ready long table
## (one row = one review x one translator group x one language),
## and writes it to output/long_table.csv
##
## Also runs the sanity checks the spec asks for (m/f counts per group,
## self-test on review_beauty_17_5.txt) and STOPS if they don't match.

suppressMessages({
  library(readxl)
  library(dplyr)
  library(tidyr)
  library(stringr)
  library(readr)
})

options(stringsAsFactors = FALSE)

data_dir <- "/home/claude/project/data"
out_dir  <- "/home/claude/project/output"
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)

## ---------------------------------------------------------------
## 1. Emotions file (File 1)
## ---------------------------------------------------------------
emo <- read_excel(file.path(data_dir, "emotions.xls"))
stopifnot(nrow(emo) == 196)

goe_cols <- names(emo)[str_starts(names(emo), "goe_")]
stopifnot(length(goe_cols) == 28)
# explicitly drop cardiff_* (spec: ignore completely)
emo <- emo %>% select(file, all_of(goe_cols))

## parse category / stars from filename, anchored from the end
## pattern: review_<category>_<index>_<stars>.txt
parse_re <- "^review_(.+)_(\\d+)_(\\d)\\.txt$"
stopifnot(all(str_detect(emo$file, parse_re)))

emo <- emo %>%
  mutate(
    category = str_match(file, parse_re)[, 2],
    stars    = as.integer(str_match(file, parse_re)[, 4])
  )

cat("Categories found (", length(unique(emo$category)), "):\n", sep = "")
print(sort(unique(emo$category)))
cat("\nStar distribution:\n")
print(table(emo$stars))

## ---------------------------------------------------------------
## 2. Emotion clusters -- summed then z-scored across the 196 reviews
## ---------------------------------------------------------------
emo <- emo %>%
  mutate(
    love_cluster_raw    = goe_love + goe_caring + goe_desire,
    anger_cluster_raw   = goe_anger + goe_annoyance + goe_disapproval,
    sadness_cluster_raw = goe_sadness + goe_disappointment + goe_embarrassment +
                           goe_grief + goe_remorse
  ) %>%
  mutate(
    love_cluster    = as.numeric(scale(love_cluster_raw)),
    anger_cluster   = as.numeric(scale(anger_cluster_raw)),
    sadness_cluster = as.numeric(scale(sadness_cluster_raw)),
    # sensitivity-check predictor: single goe_love, z-scored
    love_single     = as.numeric(scale(goe_love))
  )

emo_slim <- emo %>%
  select(file, category, stars,
         love_cluster, anger_cluster, sadness_cluster, love_single,
         love_cluster_raw, anger_cluster_raw, sadness_cluster_raw)

## ---------------------------------------------------------------
## 3. Gender files (Files 2 & 3)
## ---------------------------------------------------------------
gender_ru <- read_delim(file.path(data_dir, "gender_russian.csv"),
                         delim = ";", show_col_types = FALSE,
                         locale = locale(encoding = "UTF-8"))
names(gender_ru)[1] <- str_remove(names(gender_ru)[1], "^\\ufeff")
gender_hr <- read_delim(file.path(data_dir, "gender_croatian.csv"),
                         delim = ",", show_col_types = FALSE)

stopifnot(nrow(gender_ru) == 196, nrow(gender_hr) == 196)

group_cols <- c("gender_gpt4", "gender_llama", "gender_mistral",
                 "gender_prof", "gender_stud")
stopifnot(all(group_cols %in% names(gender_ru)))
stopifnot(all(group_cols %in% names(gender_hr)))

clean_label <- function(x) str_trim(str_to_lower(x))

to_long_gender <- function(df, lang) {
  df %>%
    rename(file = filename) %>%
    mutate(across(all_of(group_cols), clean_label)) %>%
    pivot_longer(cols = all_of(group_cols),
                 names_to = "group", values_to = "label") %>%
    mutate(group = str_remove(group, "^gender_"),
           language = lang) %>%
    # keep ONLY exact m / f, AFTER lowercasing+trimming (per spec warning)
    filter(label %in% c("m", "f")) %>%
    mutate(feminine = as.integer(label == "f"))
}

long_ru <- to_long_gender(gender_ru, "russian")
long_hr <- to_long_gender(gender_hr, "croatian")

long_gender <- bind_rows(long_ru, long_hr)

## ---------------------------------------------------------------
## 4. Join with emotion/category/stars data
## ---------------------------------------------------------------
long_table <- long_gender %>%
  inner_join(emo_slim, by = "file") %>%
  mutate(
    group    = factor(group, levels = c("prof", "stud", "gpt4", "llama", "mistral")),
    language = factor(language, levels = c("russian", "croatian")),
    category = factor(category),
    review_id = file
  )

## rows that had a gender label but NO matching emotion row (shouldn't happen)
unmatched <- anti_join(long_gender, emo_slim, by = "file")
if (nrow(unmatched) > 0) {
  cat("\nWARNING: ", nrow(unmatched), " gender rows had no matching emotion row:\n")
  print(unmatched %>% distinct(file))
}

cat("\nTotal long-table rows:", nrow(long_table), "\n")
cat("  Russian: ", sum(long_table$language == "russian"), "\n")
cat("  Croatian:", sum(long_table$language == "croatian"), "\n")

## ---------------------------------------------------------------
## 5. SANITY CHECK 1: m/f counts per group, per language
## ---------------------------------------------------------------
expected <- tribble(
  ~group,    ~language,   ~expected_n, ~expected_pct_f,
  "prof",    "russian",   124,         29.0,
  "stud",    "russian",   118,         22.9,
  "gpt4",    "russian",   134,         15.7,
  "llama",   "russian",   125,         19.2,
  "mistral", "russian",   136,         16.9,
  "prof",    "croatian",  139,         43.2,
  "stud",    "croatian",  133,         35.3,
  "gpt4",    "croatian",  122,         13.9,
  "llama",   "croatian",  132,         11.4,
  "mistral", "croatian",  126,         17.5
)

observed <- long_table %>%
  group_by(group, language) %>%
  summarise(observed_n = n(),
            observed_pct_f = round(100 * mean(feminine), 1),
            .groups = "drop") %>%
  mutate(group = as.character(group), language = as.character(language))

check <- expected %>%
  left_join(observed, by = c("group", "language")) %>%
  mutate(n_match   = observed_n == expected_n,
         pct_match = abs(observed_pct_f - expected_pct_f) <= 0.15)

cat("\n===== SANITY CHECK: m/f counts per group =====\n")
print(as.data.frame(check), row.names = FALSE)

if (!all(check$n_match) || !all(check$pct_match)) {
  cat("\n*** MISMATCH DETECTED in sanity check 1. STOPPING per spec instructions. ***\n")
  quit(status = 1)
} else {
  cat("\nAll group N and %f match the spec's numbers. Proceeding.\n")
}

## RU-Llama known hole: should be 194, not 196
ru_llama_n <- long_table %>% filter(language == "russian", group == "llama") %>%
  distinct(file) %>% nrow()
# Note: this counts distinct reviews that have an m/f label for RU-llama,
# not total reviews attempted (which includes x/other labels). We check the
# two specific missing files separately below.
missing_check <- c("review_grocery+gourmet-food_11_5.txt", "review_video-games_66_1.txt")
ru_llama_raw <- gender_ru %>% filter(filename %in% missing_check) %>%
  select(filename, gender_llama)
cat("\n===== RU-Llama known hole check =====\n")
print(as.data.frame(ru_llama_raw), row.names = FALSE)

## ---------------------------------------------------------------
## 6. SANITY CHECK 2: self-test on review_beauty_17_5.txt
## ---------------------------------------------------------------
cat("\n===== SELF-TEST: review_beauty_17_5.txt =====\n")
self_test_ru <- long_table %>%
  filter(file == "review_beauty_17_5.txt", language == "russian") %>%
  arrange(group) %>%
  select(group, label, feminine)
self_test_hr <- long_table %>%
  filter(file == "review_beauty_17_5.txt", language == "croatian") %>%
  arrange(group) %>%
  select(group, label, feminine)

cat("Russian (expect 5 rows, feminine = gpt4:1, llama:1, mistral:0, prof:1, stud:1):\n")
print(as.data.frame(self_test_ru), row.names = FALSE)
cat("\nCroatian (expect 4 rows, feminine = gpt4:0, llama:0, mistral:1, prof:1; stud drops as x):\n")
print(as.data.frame(self_test_hr), row.names = FALSE)

exp_ru <- c(gpt4 = 1, llama = 1, mistral = 0, prof = 1, stud = 1)
obs_ru <- setNames(self_test_ru$feminine, self_test_ru$group)
ru_ok <- nrow(self_test_ru) == 5 && all(exp_ru[names(obs_ru)] == obs_ru)

exp_hr <- c(gpt4 = 0, llama = 0, mistral = 1, prof = 1)
obs_hr <- setNames(self_test_hr$feminine, self_test_hr$group)
hr_ok <- nrow(self_test_hr) == 4 && all(exp_hr[names(obs_hr)] == obs_hr)

cat("\nRussian self-test PASS:", ru_ok, "\n")
cat("Croatian self-test PASS:", hr_ok, "\n")

if (!ru_ok || !hr_ok) {
  cat("\n*** SELF-TEST FAILED. STOPPING per spec instructions. ***\n")
  quit(status = 1)
}

## ---------------------------------------------------------------
## 7. Descriptive check: positive vs negative reviews, %feminine
## ---------------------------------------------------------------
long_table <- long_table %>%
  mutate(polarity = ifelse(stars >= 4, "positive (4-5)", "negative (1-2)"))

desc_check <- long_table %>%
  group_by(language, group, polarity) %>%
  summarise(pct_f = round(100 * mean(feminine), 1), n = n(), .groups = "drop") %>%
  pivot_wider(names_from = polarity, values_from = c(pct_f, n)) %>%
  mutate(diff_pp = `pct_f_positive (4-5)` - `pct_f_negative (1-2)`)

cat("\n===== DESCRIPTIVE CHECK: %feminine, positive vs negative reviews =====\n")
print(as.data.frame(desc_check), row.names = FALSE)
cat("\nOverall (pooled across groups) mean difference (pp):",
    round(mean(desc_check$diff_pp, na.rm = TRUE), 1), "\n")

## ---------------------------------------------------------------
## 8. Write outputs
## ---------------------------------------------------------------
write_csv(long_table, file.path(out_dir, "long_table.csv"))
write_csv(check, file.path(out_dir, "sanity_check_group_counts.csv"))
write_csv(desc_check, file.path(out_dir, "sanity_check_polarity.csv"))

cat("\nWrote:", file.path(out_dir, "long_table.csv"), "\n")
cat("Done.\n")
