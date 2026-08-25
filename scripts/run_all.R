## run_all.R -- rerun the entire analysis top to bottom
## Usage: Rscript scripts/run_all.R
## (run from the project root, i.e. the directory containing scripts/ and data/)

here <- normalizePath(".")
cat("Running from:", here, "\n")

source("scripts/01_build_long_table.R")
source("scripts/02_fit_models.R")
source("scripts/03_forest_plot_and_exploratory.R")

cat("\n\n================ PIPELINE COMPLETE ================\n")
cat("All outputs are in output/\n")
