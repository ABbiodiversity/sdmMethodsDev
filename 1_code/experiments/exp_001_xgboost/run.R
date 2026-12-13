# ---
# title: Run Experiment 001 - Boosted Regression Trees for Habitat
# author: Brendan Casey
# created: 2026-10-03
# inputs:
#   - the published test dataset (harness/data_source.R)
#   - exp_000, the v2 baseline, from the share (run_store.R)
#   - species.csv in this folder: exp_000's species
# outputs:
#   in 2_pipeline/exp_001_xgboost/:
#     - <run>/<region>/ result stores (with _models/), and
#       run_log.csv
#     - predictions/<run>/<species>__current.rds, the maps
#   in 3_output/exp_001_xgboost/:
#     - tables/ (summaries, prediction_summary.csv, and
#       comparison_metrics.csv against exp_000), maps/,
#       run_record.md
#     - tables/map_comparison*.csv and figures/map_compare/, its
#       maps against exp_000's (map_compare_step())
# notes:
#   - Does xgboost fit the habitat stage better than v2's GLMs?
#     See README.md. Only each spec's `habitat_stage` changes
#     (via replace_stage_method()); v2's climate stage is kept
#     and carried as `Climate`. For mammals, xgboost fits both
#     hurdle halves.
#   - Settings are untuned (see methods/engines/xgboost.R): this
#     tests the pipeline, not the method's best.
# ---

# 1. Setup ----

## 1.1 Load the framework ----
exp_dir <- "1_code/experiments/exp_001_xgboost"

source("1_code/harness/harness.R")
load_framework()

## 1.2 The change: fit the habitat stage with xgboost ----
xgb_settings <- list(
  nrounds = 1000, # the most rounds; early stopping picks
  eta = 0.05, # learning rate
  max_depth = 3, # tree complexity
  subsample = 0.5, # share of rows each tree sees
  min_child_weight = 1 # smallest leaf, in weighted rows
)

# One call per run: each spec names its own habitat stage
specs <- lapply(
  standard_specs(),
  replace_stage_method,
  engine = "xgboost",
  control = xgb_settings
)

## 1.3 Configure the run ----
# Same species and seed as exp_000
config <- experiment_config(
  id = "exp_001_xgboost",
  taxa = names(specs),
  species = file.path(exp_dir, "species.csv"),
  # 5 checks the pipeline runs; 100 for a result to read
  n_bootstraps = 100,
  seed = 20260909,
  specs = specs,
  workers = 12,
  # Map every species with the harness defaults, as exp_000 does,
  # so its maps can be compared with exp_000's. Prediction on at
  # fit time also saves the xgboost objects the maps need.
  prediction = prediction_config(enabled = TRUE)
)

# 2. Run ----
# Fit, map, summarize, and compare with exp_000: the model fit,
# then the maps cell by cell (harness/map_compare.R)
results <- run_experiment(
  config,
  steps = list(map_compare = map_compare_step())
)

# End of script ----
