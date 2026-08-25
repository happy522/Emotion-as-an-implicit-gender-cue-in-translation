#!/bin/bash
# run_all.sh -- rerun the full Python pipeline top to bottom.
# Usage: bash scripts_py/run_all.sh
# (run from the project root, i.e. the directory containing scripts_py/ and data/)
#
# Split by language because each glmm fit is MCMC-based (bambi/PyMC) and the
# full set of 8 models (M0/M1/M2/sensitivity x 2 languages) takes a few
# minutes; splitting keeps each step's runtime predictable.

set -e
cd "$(dirname "$0")/.."

echo "=== Step 1: build long table + sanity checks ==="
python3 scripts_py/01_build_long_table.py

echo "=== Step 2: fit models (Russian) ==="
python3 scripts_py/02_fit_models.py russian

echo "=== Step 2: fit models (Croatian) ==="
python3 scripts_py/02_fit_models.py croatian

echo "=== Step 3: exploratory single-label sweep (Russian) ==="
python3 scripts_py/03_exploratory.py russian

echo "=== Step 3: exploratory single-label sweep (Croatian) ==="
python3 scripts_py/03_exploratory.py croatian

echo "=== Combining results + building forest plot ==="
python3 scripts_py/04_combine_and_plot.py

echo "=== PIPELINE COMPLETE. Outputs in output_py/ ==="
