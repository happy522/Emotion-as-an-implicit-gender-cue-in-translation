## 03_forest_plot_and_exploratory.R
## RQ5: forest plot comparing Russian vs Croatian estimates (M1: stars + 3 clusters)
## Optional appendix: single-label exploratory sweep (7 labels that vary in the corpus)

suppressMessages({
  library(lme4)
  library(dplyr)
  library(tidyr)
  library(stringr)
  library(readr)
  library(ggplot2)
  library(broom.mixed)
  library(readxl)
})

out_dir <- "/home/claude/project/output"
data_dir <- "/home/claude/project/data"

rq5 <- read_csv(file.path(out_dir, "rq5_comparison_table.csv"), show_col_types = FALSE)

term_labels <- c(
  stars = "Stars (RQ1)",
  love_cluster = "Love cluster (RQ3)",
  anger_cluster = "Anger cluster (RQ3)",
  sadness_cluster = "Sadness cluster (RQ3)"
)

rq5 <- rq5 %>%
  mutate(
    term_label = factor(term_labels[term], levels = rev(term_labels)),
    language = factor(language, levels = c("Russian", "Croatian"))
  )

p <- ggplot(rq5, aes(x = OR, y = term_label, color = language)) +
  geom_vline(xintercept = 1, linetype = "dashed", color = "grey50") +
  geom_pointrange(aes(xmin = conf.low, xmax = conf.high),
                   position = position_dodge(width = 0.5), size = 0.6) +
  scale_x_log10() +
  scale_color_manual(values = c("Russian" = "#2c3e91", "Croatian" = "#c0392b")) +
  labs(
    title = "RQ5: Russian vs Croatian -- odds ratios from M1",
    subtitle = "feminine ~ stars + category + group + love + anger + sadness + (1|review_id)",
    x = "Odds ratio (log scale), 95% Wald CI",
    y = NULL, color = "Language"
  ) +
  theme_minimal(base_size = 11) +
  theme(panel.grid.minor = element_blank(),
        legend.position = "bottom",
        plot.title = element_text(size = 13, face = "bold"),
        plot.subtitle = element_text(size = 8.5, color = "grey30"))

ggsave(file.path(out_dir, "forest_plot_rq5.png"), p, width = 9, height = 5, dpi = 220)
cat("Saved forest plot to", file.path(out_dir, "forest_plot_rq5.png"), "\n")

## ---------------------------------------------------------------
## Optional exploratory appendix: single-label sweep
## ---------------------------------------------------------------
long_table <- read_csv(file.path(out_dir, "long_table.csv"), show_col_types = FALSE) %>%
  mutate(group = factor(group, levels = c("prof","stud","gpt4","llama","mistral")),
         category = factor(category), review_id = factor(review_id))

emo <- read_excel(file.path(data_dir, "emotions.xls"))
parse_re <- "^review_(.+)_(\\d+)_(\\d)\\.txt$"

labels_to_test <- c("goe_admiration", "goe_disappointment", "goe_love",
                     "goe_approval", "goe_disapproval", "goe_annoyance", "goe_joy")

emo_z <- emo %>%
  select(file, all_of(labels_to_test)) %>%
  mutate(across(all_of(labels_to_test), ~ as.numeric(scale(.x)), .names = "{.col}_z"))

long_with_labels <- long_table %>%
  select(-any_of(labels_to_test)) %>%
  inner_join(emo_z %>% select(file, ends_with("_z")), by = "file")

fit_single_label <- function(df, lang_name, label) {
  zcol <- paste0(label, "_z")
  form <- as.formula(paste0(
    "feminine ~ stars + category + group + ", zcol, " + (1 | review_id)"
  ))
  ctrl <- glmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))
  m <- tryCatch(
    glmer(form, data = df, family = binomial, control = ctrl),
    error = function(e) NULL, warning = function(w) {
      suppressWarnings(glmer(form, data = df, family = binomial, control = ctrl))
    }
  )
  if (is.null(m)) return(NULL)
  tidy(m, effects = "fixed", conf.int = TRUE, conf.method = "Wald",
       exponentiate = TRUE) %>%
    filter(term == zcol) %>%
    mutate(label = label, language = lang_name)
}

df_ru2 <- long_with_labels %>% filter(language == "russian")
df_hr2 <- long_with_labels %>% filter(language == "croatian")

explor_results <- bind_rows(
  lapply(labels_to_test, function(l) fit_single_label(df_ru2, "Russian", l)),
  lapply(labels_to_test, function(l) fit_single_label(df_hr2, "Croatian", l))
) %>%
  select(language, label, estimate, conf.low, conf.high, p.value) %>%
  rename(OR = estimate) %>%
  arrange(label, language)

write_csv(explor_results, file.path(out_dir, "exploratory_single_labels.csv"))
cat("\n===== EXPLORATORY (appendix, optional): single-label sweep =====\n")
print(as.data.frame(explor_results), row.names = FALSE)

cat("\nDone.\n")
