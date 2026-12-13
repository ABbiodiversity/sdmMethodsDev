# ---
# title: Compare exp_000's Maps with v2's Maps (Experiment 000)
# author: Brendan Casey
# created: 2026-12-10
# inputs:
#   - `config` and `results`, from run.R, with prediction enabled
#   - 2_pipeline/exp_000_parity_v2/predictions/<run>/, the harness
#     maps from the predict step
#   - 2_pipeline/exp_000_parity_v2/v2_published/predictions/<run>/,
#     the maps of v2's published coefficients, written by
#     04_compare_predictions.R (run it first)
#   - 3_output/exp_000_parity_v2/tables/prediction_summary.csv and
#     the prediction grid
# outputs:
#   - 3_output/exp_000_parity_v2/tables/:
#     - map_comparison_v2.csv: one row per species, scenario,
#       stratification and scale
#     - map_comparison_v2_zonal.csv: one row per species, scenario,
#       zone variable and zone
#     - map_comparison_v2_summary.csv: median and range across
#       species, per taxon, stratification, scale and metric
#   - 3_output/exp_000_parity_v2/figures/map_compare_v2/
#     (gitignored): per species the difference histogram, the
#     difference map and the scatter; the component and zonal
#     charts
#   - `results$map_comparison_v2`
# notes:
#   - The same spatial comparison every experiment makes against
#     exp_000 (harness/map_compare.R and map_plots.R; Pontius
#     2022), here with v2 as the baseline: x is v2, y is exp_000,
#     so a positive MD means the harness predicts more than v2.
#   - "v2" is the map of v2's published coefficients through the
#     predict step (layer B of 04_compare_predictions.R), not v2's
#     own map files, which the repository does not hold. For birds
#     and plants those coefficients are the median of each term
#     over v2's draws, which need not form a model any draw
#     resembles (docs/prediction_design.md section 10), so part of
#     the difference is that construction, not the fit.
#   - Bryum.All has no published v2 coefficients; it is reported
#     as "no baseline map".
#   - Tables carry a `_v2` suffix so they stay apart from the
#     experiment-vs-exp_000 tables (map_comparison.csv) that
#     collect_map_comparisons() gathers.
# ---

# 1. Setup ----

## 1.1 Load packages ----
library(data.table) # tables (version: 1.18.0)

## 1.2 Settings and helpers ----
exp_dir <- file.path(config$project_root, "1_code", "experiments",
                     "exp_000_parity_v2")
# v2_published_dir(), where step 04 saves the v2 maps
source(file.path(exp_dir, "utils", "v2_published_map.R"))

settings <- config$prediction

# The map statistic compared, and the species drawn (NULL for
# every species compared; figures take about 3 s a species)
compare_stat <- "median_draw"
figure_species <- NULL

# 2. Compare ----

v2_dir <- v2_published_dir(config)

if (!isTRUE(settings$enabled)) {
  message("Map comparison with v2: prediction is off; skipped.")
} else if (!dir.exists(file.path(v2_dir, "predictions"))) {
  message(
    "Map comparison with v2: no v2 maps in ", v2_dir, ". Run ",
    "04_compare_predictions.R first; skipped."
  )
} else {
  ## 2.1 The tables ----
  # Province, by north/south/blend band and by Natural Region, and
  # zonal summaries, as compare_map_predictions() makes them
  grid <- load_spatial_grid(settings$grid_dir)
  cells <- grid$cells[, c("LinkID", "wN", "AreaKm2", "NrName",
                          "NsrName", "LufName"), drop = FALSE]
  jobs <- lapply(spatial_jobs(config), function(job) {
    list(run = job$label, taxon = job$taxon, species = job$species)
  })

  compared <- compare_map_set(
    jobs, "v2 published", settings$scenarios, config$pipeline_dir,
    v2_dir, cells, compare_stat,
    strata = c("wn_band", "NrName"),
    zones = c("NrName", "NsrName", "LufName"),
    weights = NULL,
    # v2's published coefficients are not drawn, so only exp_000's
    # draw count is known
    draws = list(
      candidate = prediction_draw_counts(config$out_dir),
      baseline = NULL
    )
  )

  tables <- file.path(config$out_dir, "tables")
  dir.create(tables, recursive = TRUE, showWarnings = FALSE)
  fwrite(compared$comparison,
         file.path(tables, "map_comparison_v2.csv"), na = "")
  fwrite(compared$zonal,
         file.path(tables, "map_comparison_v2_zonal.csv"), na = "")
  fwrite(compared$summary,
         file.path(tables, "map_comparison_v2_summary.csv"),
         na = "")

  shown <- compared$comparison[
    status == "ok" & scale == "response" &
      stratification == "wn_band",
    .(taxon, species, md = signif(md, 3), mad = signif(mad, 3),
      allocation_share = round(allocation_share, 2),
      r = round(correlation, 3), slope = round(slope, 3))
  ]
  cat("\nexp_000 maps against v2's published coefficients:\n")
  print(shown, nrows = 100)

  missed <- unique(compared$comparison[status != "ok",
                                       .(species, status)])

  if (nrow(missed) > 0) {
    message("Not compared: ",
            paste0(missed$species, " (", missed$status, ")",
                   collapse = ", "))
  }

  ## 2.2 The figures ----
  write_map_comparison_figures(
    config,
    species = figure_species,
    baseline = NULL,
    scenario = settings$scenarios[1],
    stat = compare_stat,
    baseline_pipeline_dir = v2_dir,
    baseline_label = "v2 published",
    figure_dir = file.path(config$out_dir, "figures",
                           "map_compare_v2"),
    comparison = compared$comparison,
    zonal = compared$zonal
  )

  results$map_comparison_v2 <- compared
}

# End of script ----
