## 02_fit_models.R
## Fits M0 / M1 / M2 mixed-effects logistic regressions, separately for
## Russian and Croatian, plus the pre-registered sensitivity check.
## Writes: OR/CI tables, LRT results, model objects (.rds), and a
## forest-plot-ready comparison table for RQ5.

suppressMessages({
  library(lme4)
  library(dplyr)
  library(tidyr)
  library(stringr)
  library(readr)
  library(broom.mixed)
})

out_dir <- "/home/claude/project/output"
long_table <- read_csv(file.path(out_dir, "long_table.csv"), show_col_types = FALSE)

long_table <- long_table %>%
  mutate(
    group    = factor(group, levels = c("prof", "stud", "gpt4", "llama", "mistral")),
    category = factor(category),
    review_id = factor(review_id)
  )

fit_one_language <- function(df, lang_name) {
  cat("\n\n============================================================\n")
  cat("LANGUAGE:", lang_name, " (n =", nrow(df), "obs, ",
      n_distinct(df$review_id), "reviews)\n")
  cat("============================================================\n")

  ctrl <- glmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))

  m0 <- glmer(feminine ~ stars + category + group + (1 | review_id),
              data = df, family = binomial, control = ctrl)

  m1 <- glmer(feminine ~ stars + category + group +
                love_cluster + anger_cluster + sadness_cluster +
                (1 | review_id),
              data = df, family = binomial, control = ctrl)

  m2 <- glmer(feminine ~ stars + category + group +
                love_cluster + anger_cluster + sadness_cluster +
                (love_cluster + anger_cluster + sadness_cluster):group +
                (1 | review_id),
              data = df, family = binomial, control = ctrl)

  # sensitivity check: M1 with single goe_love (z) instead of love_cluster
  m1_sens <- glmer(feminine ~ stars + category + group +
                      love_single + anger_cluster + sadness_cluster +
                      (1 | review_id),
                    data = df, family = binomial, control = ctrl)

  lrt_m0_m1 <- anova(m0, m1)
  lrt_m1_m2 <- anova(m1, m2)

  cat("\n--- M0 vs M1 (RQ2: does emotion matter at all?) ---\n")
  print(lrt_m0_m1)

  cat("\n--- M1 vs M2 (RQ4: does group modulate the emotion effect?) ---\n")
  print(lrt_m1_m2)

  conv0 <- length(m0@optinfo$conv$lme4$messages)
  conv1 <- length(m1@optinfo$conv$lme4$messages)
  conv2 <- length(m2@optinfo$conv$lme4$messages)
  cat("\nConvergence messages -- M0:", conv0, " M1:", conv1, " M2:", conv2, "\n")
  if (conv0 > 0) print(m0@optinfo$conv$lme4$messages)
  if (conv1 > 0) print(m1@optinfo$conv$lme4$messages)
  if (conv2 > 0) print(m2@optinfo$conv$lme4$messages)

  tidy_or <- function(model, model_name) {
    broom.mixed::tidy(model, effects = "fixed", conf.int = TRUE,
                       conf.method = "Wald", exponentiate = TRUE) %>%
      mutate(model = model_name, language = lang_name)
  }

  tab0 <- tidy_or(m0, "M0")
  tab1 <- tidy_or(m1, "M1")
  tab2 <- tidy_or(m2, "M2")
  tab_sens <- tidy_or(m1_sens, "M1_sensitivity_love_single")

  list(
    models = list(m0 = m0, m1 = m1, m2 = m2, m1_sens = m1_sens),
    lrt = list(m0_vs_m1 = lrt_m0_m1, m1_vs_m2 = lrt_m1_m2),
    tables = bind_rows(tab0, tab1, tab2, tab_sens),
    convergence = c(m0 = conv0, m1 = conv1, m2 = conv2)
  )
}

df_ru <- long_table %>% filter(language == "russian")
df_hr <- long_table %>% filter(language == "croatian")

res_ru <- fit_one_language(df_ru, "Russian")
res_hr <- fit_one_language(df_hr, "Croatian")

## ---------------------------------------------------------------
## Save model objects
## ---------------------------------------------------------------
saveRDS(res_ru$models, file.path(out_dir, "models_russian.rds"))
saveRDS(res_hr$models, file.path(out_dir, "models_croatian.rds"))

## ---------------------------------------------------------------
## Combined OR/CI table
## ---------------------------------------------------------------
all_tables <- bind_rows(res_ru$tables, res_hr$tables) %>%
  select(language, model, term, estimate, std.error, statistic, p.value,
         conf.low, conf.high) %>%
  rename(OR = estimate, SE_logOR = std.error, z = statistic) %>%
  arrange(language, model, term)

write_csv(all_tables, file.path(out_dir, "model_results_all.csv"))

## ---------------------------------------------------------------
## LRT summary table (RQ2, RQ4)
## ---------------------------------------------------------------
lrt_summary <- bind_rows(
  tibble(language = "Russian", comparison = "M0 vs M1 (RQ2: emotion matters?)",
         chisq = res_ru$lrt$m0_vs_m1$Chisq[2], df = res_ru$lrt$m0_vs_m1$Df[2],
         p_value = res_ru$lrt$m0_vs_m1$`Pr(>Chisq)`[2]),
  tibble(language = "Russian", comparison = "M1 vs M2 (RQ4: group modulates emotion effect?)",
         chisq = res_ru$lrt$m1_vs_m2$Chisq[2], df = res_ru$lrt$m1_vs_m2$Df[2],
         p_value = res_ru$lrt$m1_vs_m2$`Pr(>Chisq)`[2]),
  tibble(language = "Croatian", comparison = "M0 vs M1 (RQ2: emotion matters?)",
         chisq = res_hr$lrt$m0_vs_m1$Chisq[2], df = res_hr$lrt$m0_vs_m1$Df[2],
         p_value = res_hr$lrt$m0_vs_m1$`Pr(>Chisq)`[2]),
  tibble(language = "Croatian", comparison = "M1 vs M2 (RQ4: group modulates emotion effect?)",
         chisq = res_hr$lrt$m1_vs_m2$Chisq[2], df = res_hr$lrt$m1_vs_m2$Df[2],
         p_value = res_hr$lrt$m1_vs_m2$`Pr(>Chisq)`[2])
)
write_csv(lrt_summary, file.path(out_dir, "lrt_summary.csv"))

cat("\n\n===== LRT SUMMARY =====\n")
print(as.data.frame(lrt_summary), row.names = FALSE)

## ---------------------------------------------------------------
## RQ5: RU vs HR side-by-side comparison table (M1 cluster ORs + stars OR)
## ---------------------------------------------------------------
rq5_terms <- c("stars", "love_cluster", "anger_cluster", "sadness_cluster")
rq5_table <- all_tables %>%
  filter(model == "M1", term %in% rq5_terms) %>%
  select(language, term, OR, conf.low, conf.high) %>%
  arrange(term, language)

write_csv(rq5_table, file.path(out_dir, "rq5_comparison_table.csv"))
cat("\n\n===== RQ5 COMPARISON TABLE (M1, stars + 3 clusters) =====\n")
print(as.data.frame(rq5_table), row.names = FALSE)

## ---------------------------------------------------------------
## Convergence summary
## ---------------------------------------------------------------
conv_summary <- tibble(
  language = c("Russian", "Croatian"),
  m0_warnings = c(res_ru$convergence["m0"], res_hr$convergence["m0"]),
  m1_warnings = c(res_ru$convergence["m1"], res_hr$convergence["m1"]),
  m2_warnings = c(res_ru$convergence["m2"], res_hr$convergence["m2"])
)
write_csv(conv_summary, file.path(out_dir, "convergence_summary.csv"))
cat("\n\n===== CONVERGENCE SUMMARY =====\n")
print(as.data.frame(conv_summary), row.names = FALSE)

cat("\nDone. All outputs written to", out_dir, "\n")
