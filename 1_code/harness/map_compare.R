# ---
# title: Compare Two Prediction Maps, Cell by Cell
# author: Brendan Casey
# created: 2026-11-20
# inputs:
#   - two numeric maps over the same cells: `x`, the baseline
#     (reference), and `y`, the experiment
#   - optionally a stratum per cell, zone columns and cell weights
#   - for compare_map_predictions(): both experiments' saved maps,
#     2_pipeline/<id>/predictions/<run>/<species>__<scenario>.rds,
#     their tables/prediction_summary.csv, and the prediction grid
# outputs:
#   - map_difference(): the overall difference metrics, one row
#     per scale
#   - map_difference_zonal(): the difference by zone, one row per
#     zone variable and zone
#   - compare_map_predictions(), in the candidate's tables/:
#     - map_comparison.csv: one row per species, scenario,
#       stratification and scale, with each side's draws and caps
#     - map_comparison_zonal.csv: one row per species, scenario,
#       zone variable and zone
#     - map_comparison_summary.csv: median and range across
#       species, per taxon, stratification, scale and metric
# notes:
#   - Metrics follow Pontius (2022), Metrics That Make a
#     Difference, ch. 8-9 (doi:10.1007/978-3-030-70765-1). With
#     D = y - x: the mean deviation (MD), the mean absolute
#     deviation (MAD), MAD split into quantity (|MD|) and
#     allocation, and allocation split into across and within
#     strata. quantity + allocation_across + allocation_within ==
#     mad.
#   - Pearson r and the slope of y on x use one denominator for
#     variance and covariance, so slope = cov / var exactly.
#   - Unweighted by default, as Pontius assumes equal-area cells;
#     `weights` (e.g. AreaKm2) weights every sum and moment.
#   - The grid is a census, so no p-values or significance. RMSE,
#     R-squared, Nash-Sutcliffe E, Willmott's d and kappa are left
#     out on purpose.
#   - The name compare_maps() is taken by exp_000's
#     04_compare_predictions.R, which runs where harness functions
#     are visible; do not reuse it here.
#   - Two maps are compared only when they were made alike: same
#     grid version, scenario, statistic, extent, caps_from,
#     regions rule, draw rule and cells (check_map_alignment()).
#     A different number of fitted draws is a warning. A species
#     that cannot be compared is a row with its `status`.
#   - Reads the predict step's files; changes nothing in
#     predict_spatial.R.
#   - An experiment runs it with the opt-in step
#     `steps = list(map_compare = map_compare_step())`; figures
#     are in map_plots.R. docs/map_comparison.md describes the
#     metrics, the checks and what is left out.
# ---

# 1. Setup ----

## 1.1 Load packages ----
library(data.table) # grouped sums and long tables (version: 1.18.0)

# 2. Helpers ----

## 2.1 paired_cells() ----

#' Check Two Maps and Find the Cells Both Cover
#'
#' @param x,y Numeric, one value per cell.
#' @param weights Numeric or NULL. Cell weights, finite and not
#'   negative.
#' @param ... Further per-cell vectors (strata, zone tables) whose
#'   length (or rows) must match `x`. NULL entries are skipped.
#' @return A list: `keep` (logical, both non-NA), `na_mismatch`
#'   (cells non-NA on one side only), and `w` (weights, 1 when
#'   `weights` is NULL).
#'
#' @example # Example usage of the function
#' # paired_cells(c(1, NA, 3), c(1, 2, NA))
paired_cells <- function(x, y, weights = NULL, ...) {
  if (!is.numeric(x) || !is.numeric(y)) {
    stop("`x` and `y` must be numeric.", call. = FALSE)
  }

  if (length(x) != length(y)) {
    stop("`x` and `y` differ in length (", length(x), " and ",
         length(y), ").", call. = FALSE)
  }

  others <- Filter(Negate(is.null), list(weights = weights, ...))

  for (name in names(others)) {
    one <- others[[name]]
    size <- if (is.data.frame(one)) nrow(one) else length(one)

    if (size != length(x)) {
      stop("`", name, "` has ", size, " values; `x` has ",
           length(x), ".", call. = FALSE)
    }
  }

  if (!is.null(weights) &&
        (!is.numeric(weights) || any(!is.finite(weights)) ||
           any(weights < 0))) {
    stop("`weights` must be finite and not negative.",
         call. = FALSE)
  }

  keep <- !is.na(x) & !is.na(y)

  if (!any(keep)) {
    stop("No cell has a value in both maps, so there is nothing ",
         "to compare.", call. = FALSE)
  }

  w <- if (is.null(weights)) rep(1, length(x)) else weights

  if (sum(w[keep]) <= 0) {
    stop("The weights of the compared cells sum to zero.",
         call. = FALSE)
  }

  list(
    keep = keep,
    na_mismatch = sum(is.na(x) != is.na(y)),
    w = w
  )
}

## 2.2 weighted_moments() ----

#' Weighted Means, Variances and Covariance with One Denominator
#'
#' Dividing variance and covariance by the same total weight
#' makes slope = cov / var exact, as Pontius defines it.
#'
#' @param x,y Numeric, complete.
#' @param w Numeric weights, same length.
#' @return A list: `mean_x`, `mean_y`, `correlation`, `slope`, and
#'   `constant_x`, `constant_y` (logical).
#'
#' @example # Example usage of the function
#' # weighted_moments(c(8, 9, 11, 12), c(4, 5, 15, 16), rep(1, 4))
weighted_moments <- function(x, y, w) {
  total <- sum(w)
  mean_x <- sum(w * x) / total
  mean_y <- sum(w * y) / total

  # Exact constancy, not a variance threshold: a mean of equal
  # values can carry rounding, so the variance need not be 0
  constant_x <- diff(range(x)) == 0
  constant_y <- diff(range(y)) == 0

  var_x <- sum(w * (x - mean_x)^2) / total
  var_y <- sum(w * (y - mean_y)^2) / total
  cov_xy <- sum(w * (x - mean_x) * (y - mean_y)) / total

  list(
    mean_x = mean_x,
    mean_y = mean_y,
    correlation = if (constant_x || constant_y) {
      NA_real_
    } else {
      cov_xy / sqrt(var_x * var_y)
    },
    slope = if (constant_x) NA_real_ else cov_xy / var_x,
    constant_x = constant_x,
    constant_y = constant_y
  )
}

## 2.3 log_eps() ----

#' The Offset That Puts Two Maps on a Log Scale
#'
#' A share (1%) of the baseline's mean, used for both maps so x
#' and y share one transform. Not the smallest positive value:
#' prediction maps hold cells at a numerical floor (2.2e-16 from
#' the logit inverse) or exactly 0, and an offset that small sends
#' those cells to log values near -36, far from every other cell,
#' where they alone set r and the slope (found in the first
#' exp_001 vs exp_000 run, 2026-12-10). At 1% of the mean they sit
#' near the low end of the data. It is also the difference map's
#' grey-out threshold. NA when any value is negative (the log
#' scale is for non-negative maps) or the baseline's mean is 0.
#'
#' @param x,y Numeric, complete. `x` is the baseline.
#' @param w Numeric. Cell weights, as map_difference() uses them.
#' @param share Numeric. The share of the baseline's mean.
#' @return Numeric, one value.
#'
#' @example # Example usage of the function
#' # log_eps(c(0, 0.2, 1, 4), c(0.1, 0, 3, 8), rep(1, 4)) # 0.013
log_eps <- function(x, y, w = rep(1, length(x)), share = 0.01) {
  if (any(c(x, y) < 0)) {
    return(NA_real_)
  }

  centre <- sum(w * x) / sum(w)

  if (centre <= 0) {
    return(NA_real_)
  }

  share * centre
}

# 3. map_difference() ----

#' How Much, and How, an Experiment's Map Differs from a Baseline
#'
#' The Pontius (2022) components of the difference D = y - x,
#' with Pearson r and the slope of y on x. A second row gives r
#' and the slope on log(x + eps) and log(y + eps); its difference
#' columns are NA, since MD and MAD are read on the response
#' scale.
#'
#' @param x Numeric. The baseline (reference) map, one value per
#'   cell.
#' @param y Numeric. The experiment's map, same cells and order.
#' @param stratum Vector or NULL. A stratum per cell, for the
#'   across / within split of allocation. NA is a stratum of its
#'   own. NULL is one stratum, so `allocation_across` is 0.
#' @param weights Numeric or NULL. Cell weights (e.g. AreaKm2);
#'   NULL weights every cell equally, as Pontius does.
#' @param eps Numeric or NULL. The log-scale offset; NULL takes
#'   1% of the baseline's (weighted) mean (log_eps()).
#' @return A data.table of two rows (`scale` "response", "log"):
#'   `n`, `na_mismatch`, `n_strata`, `weighted`, `mean_x`,
#'   `mean_y`, `md`, `mad`, `quantity`, `allocation`,
#'   `allocation_across`, `allocation_within`, `allocation_share`,
#'   `correlation`, `slope`, `eps`.
#'
#' @example # Example usage of the function
#' # x <- c(8, 9, 11, 12)
#' # map_difference(x, x + c(-7, -7, 1, 1))
#' # # md -3, mad 4, quantity 3, allocation 1, slope 3.4
map_difference <- function(x, y, stratum = NULL, weights = NULL,
                           eps = NULL) {
  # Step 1: Check the inputs and pair the cells
  paired <- paired_cells(x, y, weights, stratum = stratum)
  keep <- paired$keep
  x <- x[keep]
  y <- y[keep]
  w <- paired$w[keep]
  total <- sum(w)
  d <- y - x

  # Step 2: Overall amount of difference
  md <- sum(w * d) / total
  mad <- sum(w * abs(d)) / total
  quantity <- abs(md)

  # Step 3: Allocation across and within strata. A stratum's
  # signed sum cancels within it; what is left of it across
  # strata, beyond the overall quantity, is allocation across.
  strata <- if (is.null(stratum)) {
    rep("all", length(d))
  } else {
    addNA(factor(stratum[keep]), ifany = TRUE)
  }
  net_by_stratum <- tapply(w * d, strata, sum)
  net_by_stratum <- net_by_stratum[!is.na(net_by_stratum)]
  across <- (sum(abs(net_by_stratum)) - abs(sum(w * d))) / total
  within <- (sum(w * abs(d)) - sum(abs(net_by_stratum))) / total

  # Step 4: Pattern and gradient, on both scales
  response <- weighted_moments(x, y, w)

  if (response$constant_x || response$constant_y) {
    lost <- if (response$constant_x) {
      "correlation and slope are"
    } else {
      "correlation is"
    }
    warning(
      "One map is constant over the compared cells, so the ",
      lost, " NA.",
      call. = FALSE
    )
  }

  eps <- eps %||% log_eps(x, y, w)
  logged <- if (is.na(eps)) {
    list(mean_x = NA_real_, mean_y = NA_real_,
         correlation = NA_real_, slope = NA_real_)
  } else {
    weighted_moments(log(x + eps), log(y + eps), w)
  }

  # Step 5: One row per scale
  shared <- list(
    n = length(d),
    na_mismatch = paired$na_mismatch,
    n_strata = length(net_by_stratum),
    weighted = !is.null(weights)
  )

  rbind(
    data.table(
      scale = "response", as.data.table(shared),
      mean_x = response$mean_x, mean_y = response$mean_y,
      md = md, mad = mad, quantity = quantity,
      allocation = mad - quantity,
      allocation_across = across,
      allocation_within = within,
      allocation_share = if (mad == 0) {
        NA_real_
      } else {
        (mad - quantity) / mad
      },
      correlation = response$correlation, slope = response$slope,
      eps = eps
    ),
    data.table(
      scale = "log", as.data.table(shared),
      mean_x = logged$mean_x, mean_y = logged$mean_y,
      md = NA_real_, mad = NA_real_, quantity = NA_real_,
      allocation = NA_real_, allocation_across = NA_real_,
      allocation_within = NA_real_, allocation_share = NA_real_,
      correlation = logged$correlation, slope = logged$slope,
      eps = eps
    )
  )
}

# 4. map_difference_zonal() ----

#' Where the Difference Lies: MD and MAD by Zone
#'
#' Per zone, the zone's own MD and MAD, and its contribution to
#' the provincial values: a zone's contributions are its sums
#' over the provincial total weight, so over the zones of one
#' variable they add up to the provincial MD and MAD. Cells with
#' no zone are kept as zone NA, so the sums still close.
#'
#' @param x,y Numeric. The baseline and experiment maps, as
#'   map_difference().
#' @param zones A data.frame of one or more zone columns (e.g.
#'   NrName, NsrName, LufName), one row per cell.
#' @param weights Numeric or NULL, as map_difference().
#' @return A data.table, one row per zone variable and zone:
#'   `zone_var`, `zone`, `n_zone`, `md_zone`, `mad_zone`,
#'   `md_contribution`, `mad_contribution`, `weighted`.
#'
#' @example # Example usage of the function
#' # map_difference_zonal(
#' #   x, y, grid$cells[, c("NrName", "NsrName", "LufName")]
#' # )
map_difference_zonal <- function(x, y, zones, weights = NULL) {
  if (!is.data.frame(zones) || ncol(zones) == 0 ||
        is.null(names(zones)) || any(!nzchar(names(zones)))) {
    stop("`zones` must be a data.frame of named zone columns.",
         call. = FALSE)
  }

  # Step 1: Check the inputs and pair the cells
  paired <- paired_cells(x, y, weights, zones = zones)
  keep <- paired$keep
  w <- paired$w[keep]
  d <- y[keep] - x[keep]
  total <- sum(w)

  # Step 2: Sums by zone, one zone variable at a time
  rbindlist(lapply(names(zones), function(zone_var) {
    cells <- data.table(
      zone = as.character(zones[[zone_var]][keep]),
      w = w, wd = w * d, wad = w * abs(d)
    )

    by_zone <- cells[, list(
      n_zone = .N,
      weight = sum(w),
      sum_d = sum(wd),
      sum_abs_d = sum(wad)
    ), by = "zone"]
    setorderv(by_zone, "zone", na.last = TRUE)

    by_zone[, list(
      zone_var = zone_var,
      zone = zone,
      n_zone = n_zone,
      md_zone = sum_d / weight,
      mad_zone = sum_abs_d / weight,
      md_contribution = sum_d / total,
      mad_contribution = sum_abs_d / total,
      weighted = !is.null(weights)
    )]
  }))
}

# 5. Reading and aligning saved maps ----

## 5.1 read_map_prediction() ----

#' Read One Saved Species Map from an Experiment
#'
#' Reads the RDS the predict step writes
#' (write_species_prediction() in predict_spatial.R): the per-cell
#' maps with the grid, caps and prediction settings they were made
#' with.
#'
#' @param pipeline_dir Character. The experiment's pipeline folder,
#'   e.g. 2_pipeline/exp_000_parity_v2.
#' @param run Character. The prediction job's label (the run, or
#'   the taxon for pooled seasons), as spatial_jobs() names it.
#' @param species Character. The species, as mapped.
#' @param scenario Character. "current" or "reference".
#' @param stat Character. The map statistic: "median_draw",
#'   "mean", "sd" or "draw<b>".
#' @return A list: `values` (the `stat` map), `LinkID`, `cell`,
#'   `stat`, `species`, `run`, `scenario`, `grid`,
#'   `grid_version`, `chosen_draw`, `caps`, `settings`, `stats`
#'   (every map the file holds) and `path`.
#'
#' @example # Example usage of the function
#' # read_map_prediction("2_pipeline/exp_000_parity_v2", "bird",
#' #                     "AMRO")
read_map_prediction <- function(pipeline_dir, run, species,
                                scenario = "current",
                                stat = "median_draw") {
  path <- file.path(
    pipeline_dir, "predictions", run,
    paste0(safe_name(species), "__", scenario, ".rds")
  )

  if (!file.exists(path)) {
    stop("No saved map: ", path, call. = FALSE)
  }

  saved <- readRDS(path)

  if (!stat %in% names(saved$maps)) {
    stop(
      "The map has no `", stat, "` (it has ",
      paste(names(saved$maps), collapse = ", "), "): ", path,
      call. = FALSE
    )
  }

  values <- saved$maps[[stat]]

  if (!is.numeric(values) || length(values) != length(saved$LinkID)) {
    stop("The `", stat, "` map does not match its LinkIDs: ", path,
         call. = FALSE)
  }

  list(
    values = values,
    LinkID = saved$LinkID,
    cell = saved$cell,
    stat = stat,
    species = saved$species,
    run = saved$run,
    scenario = saved$scenario,
    grid = saved$grid,
    grid_version = grid_version(saved$grid),
    chosen_draw = saved$chosen_draw,
    caps = saved$caps,
    settings = saved$settings,
    stats = names(saved$maps),
    path = path
  )
}

## 5.2 grid_version() ----

#' The Grid Version a Map Was Made on, Without Its Folder
#'
#' The saved grid label names the folder it was read from, which
#' changes with the drive mapping; the version does not.
#'
#' @param label Character. A published_label(), e.g.
#'   "published kgrid22_bf7hfi2021_1km_v1 (//share/...)".
#' @return Character, e.g. "kgrid22_bf7hfi2021_1km_v1", or
#'   "local <folder name>" for an unpublished grid.
#'
#' @example # Example usage of the function
#' # grid_version("published kgrid_v1 (//server/kgrid_v1)")
grid_version <- function(label) {
  if (is.null(label) || length(label) != 1L || is.na(label)) {
    return(NA_character_)
  }

  if (grepl("^published ", label)) {
    return(sub("^published (\\S+).*$", "\\1", label))
  }

  paste("local", basename(sub("^local \\((.*)\\)$", "\\1", label)))
}

## 5.3 check_map_alignment() ----

#' Check Two Saved Maps Can Be Compared
#'
#' Every problem is listed at once, as experiment_config() does.
#' A problem makes the comparison invalid: the maps differ in
#' something other than the method being tested. A warning is
#' worth reading but does not stop the comparison.
#'
#' @param candidate,baseline From read_map_prediction().
#' @param n_draws Numeric or NULL. The fitted draw counts, named
#'   `candidate` and `baseline` (from prediction_summary.csv); NA
#'   where unknown.
#' @return A list of character vectors: `problems` and
#'   `warnings`, empty when fine.
#'
#' @example # Example usage of the function
#' # check_map_alignment(candidate, baseline,
#' #                     c(candidate = 100, baseline = 100))
check_map_alignment <- function(candidate, baseline,
                                n_draws = NULL) {
  problems <- character(0)
  warnings <- character(0)
  differs <- function(what, a, b) {
    if (!identical(a, b)) {
      problems <<- c(problems, paste0(
        what, " differs: ", deparse_short(b), " (baseline) vs ",
        deparse_short(a), " (candidate)"
      ))
    }
  }

  differs("grid version", candidate$grid_version,
          baseline$grid_version)
  differs("scenario", candidate$scenario, baseline$scenario)
  differs("statistic", candidate$stat, baseline$stat)
  differs("extent", candidate$settings$extent,
          baseline$settings$extent)
  differs("caps_from", candidate$settings$caps_from,
          baseline$settings$caps_from)
  # Different regions map different cells from a model, which
  # would read as allocation difference
  differs("regions", candidate$settings$regions,
          baseline$settings$regions)
  differs("draw rule", candidate$settings$draws,
          baseline$settings$draws)

  if (!identical(candidate$LinkID, baseline$LinkID)) {
    same_cells <- length(candidate$LinkID) ==
      length(baseline$LinkID) &&
      setequal(candidate$LinkID, baseline$LinkID) &&
      !anyDuplicated(candidate$LinkID)

    if (!same_cells) {
      problems <- c(problems, paste0(
        "cells differ: ", length(baseline$LinkID), " (baseline) vs ",
        length(candidate$LinkID), " (candidate), ",
        length(intersect(candidate$LinkID, baseline$LinkID)),
        " shared"
      ))
    }
  }

  # A median draw chosen from 5 draws is not comparable with one
  # chosen from 100, so this is said out loud, as compare.R does
  if (!is.null(n_draws) && all(!is.na(n_draws)) &&
        n_draws[["candidate"]] != n_draws[["baseline"]]) {
    warnings <- c(warnings, paste0(
      "different numbers of fitted draws: ", n_draws[["baseline"]],
      " (baseline) vs ", n_draws[["candidate"]], " (candidate)"
    ))
  }

  list(problems = problems, warnings = warnings)
}

## 5.4 deparse_short() ----

#' A Setting as Short Text, for Messages
#'
#' @param x Any R value.
#' @return Character, one value.
#'
#' @example # Example usage of the function
#' # deparse_short(list(LufName = "Lower Peace"))
deparse_short <- function(x) {
  if (is.null(x)) {
    return("NULL")
  }

  text <- paste(deparse(x, width.cutoff = 60L), collapse = " ")
  if (nchar(text) > 80) paste0(substr(text, 1, 77), "...") else text
}

## 5.5 wn_band() ----

#' Each Cell's North / South / Blend Band
#'
#' The rule sample_cells_for_draws() uses: north where wN is 1,
#' south where it is 0, blend between. Written on wN alone, as
#' wN + wS differs from 1 by rounding (prediction_grid_qa.md).
#'
#' @param wN Numeric. The cells' north weights.
#' @return Character, "north", "south" or "blend".
#'
#' @example # Example usage of the function
#' # wn_band(c(0, 0.4, 1)) # "south" "blend" "north"
wn_band <- function(wN) {
  ifelse(wN <= 0, "south", ifelse(wN >= 1, "north", "blend"))
}

## 5.6 prediction_draw_counts() ----

#' Fitted Draw Counts from an Experiment's Prediction Summary
#'
#' The saved maps do not record how many draws the chosen draw
#' was picked from; tables/prediction_summary.csv does.
#'
#' @param out_dir Character. The experiment's output folder.
#' @return A data.table of `run`, `species`, `scenario` and
#'   `n_draws`, or NULL when the table is missing.
#'
#' @example # Example usage of the function
#' # prediction_draw_counts("3_output/exp_000_parity_v2")
prediction_draw_counts <- function(out_dir) {
  path <- file.path(out_dir, "tables", "prediction_summary.csv")

  if (!file.exists(path)) {
    return(NULL)
  }

  rows <- fread(path)

  if (!all(c("run", "species", "scenario", "n_draws") %in%
             names(rows))) {
    return(NULL)
  }

  unique(rows[!is.na(n_draws),
              c("run", "species", "scenario", "n_draws")],
         by = c("run", "species", "scenario"))
}

# 6. Comparing an experiment's maps with a baseline's ----

## 6.1 compare_one_map() ----

#' Compare One Species and Scenario Between Two Experiments
#'
#' A missing or misaligned map is reported as a row with its
#' status, not an error, so the other species still run.
#'
#' @param job A list of `run`, `taxon` and `species`.
#' @param scenario Character.
#' @param candidate_dir,baseline_dir Character. The two
#'   experiments' pipeline folders.
#' @param cells A data.frame of grid cells: `LinkID`, `wN`,
#'   `AreaKm2` and the stratum and zone columns.
#' @param stat Character. The map statistic.
#' @param strata Character. Stratifications for the across /
#'   within split: "wn_band" or grid columns.
#' @param zones Character. Grid columns for zonal summaries.
#' @param weights NULL, or "area" to weight by AreaKm2.
#' @param draws A list of prediction_draw_counts() tables, named
#'   `candidate` and `baseline` (either may be NULL).
#' @return A list of data.tables: `rows` (one per stratification
#'   and scale) and `zonal` (NULL unless compared).
#'
#' @example # Example usage of the function
#' # compare_one_map(list(run = "bird", taxon = "bird",
#' #                      species = "AMRO"), "current",
#' #                 cand_dir, base_dir, grid$cells, "median_draw",
#' #                 "wn_band", "NrName", NULL, draws)
compare_one_map <- function(job, scenario, candidate_dir,
                            baseline_dir, cells, stat, strata,
                            zones, weights, draws) {
  label <- data.table(
    taxon = job$taxon, run = job$run, species = job$species,
    scenario = scenario, stat = stat
  )
  failed <- function(status, note) {
    list(rows = cbind(label, status = status, note = note),
         zonal = NULL)
  }
  read_side <- function(dir) {
    tryCatch(
      read_map_prediction(dir, job$run, job$species, scenario,
                          stat),
      error = function(e) e
    )
  }

  # Step 1: Both maps, checked
  candidate <- read_side(candidate_dir)

  if (inherits(candidate, "error")) {
    return(failed("no candidate map", conditionMessage(candidate)))
  }

  baseline <- read_side(baseline_dir)

  if (inherits(baseline, "error")) {
    return(failed("no baseline map", conditionMessage(baseline)))
  }

  count <- function(table) {
    if (is.null(table)) {
      return(NA_real_)
    }
    hit <- which(table$run == job$run &
                   table$species == job$species &
                   table$scenario == scenario)
    if (length(hit) == 0) {
      return(NA_real_)
    }
    as.numeric(table$n_draws[hit[1]])
  }
  n_draws <- c(candidate = count(draws$candidate),
               baseline = count(draws$baseline))
  check <- check_map_alignment(candidate, baseline, n_draws)

  if (length(check$problems) > 0) {
    return(failed("misaligned",
                  paste(check$problems, collapse = "; ")))
  }

  # Step 2: Line the cells up on LinkID: x the baseline, y the
  # candidate, both in the candidate's cell order
  at <- match(candidate$LinkID, cells$LinkID)

  if (anyNA(at)) {
    return(failed("misaligned", paste0(
      sum(is.na(at)), " cells are not on the prediction grid"
    )))
  }

  y <- candidate$values
  x <- baseline$values[match(candidate$LinkID, baseline$LinkID)]
  cells <- cells[at, , drop = FALSE]
  w <- if (identical(weights, "area")) cells$AreaKm2 else NULL

  # Step 3: The metrics, province-wide and by each stratification.
  # Warnings (a constant map) are kept in `note`, not repeated.
  notes <- check$warnings
  quietly <- function(expr) {
    withCallingHandlers(expr, warning = function(cond) {
      notes <<- c(notes, conditionMessage(cond))
      invokeRestart("muffleWarning")
    })
  }

  province <- quietly(map_difference(x, y, weights = w))
  province[, stratification := "none"]

  # r and the slope do not depend on strata, so the log row is
  # kept once, with the province
  stratified <- lapply(strata, function(s) {
    stratum <- if (s == "wn_band") wn_band(cells$wN) else cells[[s]]
    out <- quietly(map_difference(x, y, stratum = stratum,
                                  weights = w))
    out <- out[out$scale == "response", ]
    out[, stratification := s]
    out
  })

  rows <- rbindlist(c(list(province), stratified))
  setcolorder(rows, c("stratification", "scale"))

  # Step 4: What each side was made with. The RDS keeps the final
  # cap's quantile, not its value; each map's maximum shows the
  # value applied.
  first <- function(v) {
    if (length(v) == 0) NA_real_ else as.numeric(unname(v)[1])
  }
  meta <- data.table(
    n_draws_x = n_draws[["baseline"]],
    n_draws_y = n_draws[["candidate"]],
    chosen_draw_x = first(baseline$chosen_draw),
    chosen_draw_y = first(candidate$chosen_draw),
    final_cap_quantile_x = first(baseline$caps[["final"]]),
    final_cap_quantile_y = first(candidate$caps[["final"]]),
    max_x = max(x, na.rm = TRUE),
    max_y = max(y, na.rm = TRUE),
    grid = candidate$grid_version
  )

  note <- if (length(notes) > 0) {
    paste(unique(notes), collapse = "; ")
  } else {
    NA_character_
  }
  rows <- cbind(label, rows, meta, status = "ok", note = note)

  # Step 5: Where the difference lies
  zonal <- if (length(zones) > 0) {
    cbind(label, map_difference_zonal(
      x, y, as.data.frame(cells)[, zones, drop = FALSE],
      weights = w
    ))
  }

  list(rows = rows, zonal = zonal)
}

## 6.2 compare_map_set() ----

#' Compare Every Job and Scenario Between Two Experiments
#'
#' The core of compare_map_predictions(), apart from the config,
#' the grid and the writing, so it can be tested on a small grid.
#'
#' @param jobs A list of jobs, each a list of `run`, `taxon` and
#'   `species`.
#' @param baseline Character. The baseline's id, for the tables.
#' @param scenarios Character.
#' @param candidate_dir,baseline_dir,cells,stat,strata,zones,
#'   weights,draws As compare_one_map().
#' @return A list of data.tables: `comparison`, `zonal` and
#'   `summary`.
#'
#' @example # Example usage of the function
#' # compare_map_set(jobs, "exp_000_parity_v2", "current",
#' #                 cand_dir, base_dir, grid$cells, "median_draw",
#' #                 c("wn_band", "NrName"), "NrName", NULL, draws)
compare_map_set <- function(jobs, baseline, scenarios, candidate_dir,
                            baseline_dir, cells, stat, strata,
                            zones, weights, draws) {
  results <- list()

  for (scenario in scenarios) {
    for (job in jobs) {
      results[[length(results) + 1]] <- compare_one_map(
        job, scenario, candidate_dir, baseline_dir, cells, stat,
        strata, zones, weights, draws
      )
    }
  }

  comparison <- rbindlist(lapply(results, `[[`, "rows"), fill = TRUE)
  comparison[, baseline := baseline]
  comparison[, weighted := identical(weights, "area")]
  setcolorder(comparison, c("baseline", "taxon", "run", "species",
                            "scenario", "stat"))

  zonal <- rbindlist(lapply(results, `[[`, "zonal"), fill = TRUE)

  if (nrow(zonal) > 0) {
    zonal[, baseline := baseline]
    setcolorder(zonal, "baseline")
  }

  list(
    comparison = comparison,
    zonal = zonal,
    summary = summarise_map_comparisons(comparison)
  )
}

## 6.3 summarise_map_comparisons() ----

#' Median and Range of Each Metric Across Species
#'
#' @param comparison The `comparison` table of compare_map_set().
#' @return A data.table, one row per taxon, scenario, statistic,
#'   stratification, scale and metric: `n_species`, `median`,
#'   `min` and `max`. Empty when nothing compared.
#'
#' @example # Example usage of the function
#' # summarise_map_comparisons(out$comparison)
summarise_map_comparisons <- function(comparison) {
  metrics <- c(
    "md", "mad", "quantity", "allocation", "allocation_across",
    "allocation_within", "allocation_share", "correlation", "slope"
  )
  ok <- comparison[comparison$status == "ok"]

  if (nrow(ok) == 0) {
    return(data.table())
  }

  keys <- c("baseline", "taxon", "scenario", "stat",
            "stratification", "scale")
  long <- melt(ok, id.vars = c(keys, "species"),
               measure.vars = metrics, variable.name = "metric",
               variable.factor = FALSE)
  long <- long[!is.na(value)]

  long[, list(
    n_species = uniqueN(species),
    median = stats::median(value),
    min = min(value),
    max = max(value)
  ), by = c(keys, "metric")]
}

# 7. compare_map_predictions() ----

#' Compare an Experiment's Maps with Its Baseline's
#'
#' For each species the candidate mapped, reads the same run,
#' species and scenario from the baseline, checks the two maps
#' were made alike (check_map_alignment()), and reports
#' map_difference() province-wide and by stratum, and
#' map_difference_zonal(). The baseline is x, the candidate y, so
#' a positive `md` means the candidate predicts more.
#'
#' @param candidate_config An experiment_config() whose maps
#'   exist (run with prediction enabled).
#' @param baseline Character. The baseline's id; by default the
#'   config's baseline (exp_000).
#' @param stat Character. "median_draw" (default), or "mean" when
#'   both ran `draws = "all"`.
#' @param scenarios Character. Scenarios to compare.
#' @param strata Character. Stratifications for the across /
#'   within split: "wn_band" (north, south, blend) and grid
#'   columns such as "NrName". Each is a separate set of rows.
#' @param zones Character. Grid columns for zonal summaries.
#' @param weights NULL (default; equal-area cells, as Pontius) or
#'   "area" to weight by AreaKm2.
#' @param baseline_pipeline_dir,baseline_out_dir Character or
#'   NULL. The baseline's folders; NULL for baseline_dirs()'s:
#'   the share copy for exp_000, else 2_pipeline/<baseline> and
#'   3_output/<baseline>.
#' @param write Logical. Write map_comparison.csv,
#'   map_comparison_zonal.csv and map_comparison_summary.csv to
#'   the candidate's tables/.
#' @return A list of data.tables (`comparison`, `zonal`,
#'   `summary`), invisibly.
#'
#' @example # Example usage of the function
#' # out <- compare_map_predictions(config)
compare_map_predictions <- function(
  candidate_config,
  baseline = candidate_config$baseline,
  stat = "median_draw",
  scenarios = "current",
  strata = c("wn_band", "NrName"),
  zones = c("NrName", "NsrName", "LufName"),
  weights = NULL,
  baseline_pipeline_dir = NULL,
  baseline_out_dir = NULL,
  write = TRUE
) {
  # Step 1: Check the settings
  if (is.null(baseline) && (is.null(baseline_pipeline_dir) ||
                              is.null(baseline_out_dir))) {
    stop("No baseline: give `baseline` or both baseline folders.",
         call. = FALSE)
  }

  if (!is.null(weights) && !identical(weights, "area")) {
    stop("`weights` must be NULL or \"area\".", call. = FALSE)
  }

  # exp_000 is read from the share (run_store.R)
  baseline <- baseline %||% basename(baseline_pipeline_dir)

  if (is.null(baseline_pipeline_dir) || is.null(baseline_out_dir)) {
    found <- experiment_baseline_dirs(candidate_config, baseline)
    baseline_pipeline_dir <- baseline_pipeline_dir %||%
      found$pipeline_dir
    baseline_out_dir <- baseline_out_dir %||% found$out_dir
  }

  # Step 2: The grid columns the strata and zones need
  grid <- load_spatial_grid(candidate_config$prediction$grid_dir)
  needed <- unique(c("LinkID", "wN", "AreaKm2",
                     setdiff(strata, "wn_band"), zones))
  absent <- setdiff(needed, names(grid$cells))

  if (length(absent) > 0) {
    stop("Not grid columns: ", paste(absent, collapse = ", "),
         call. = FALSE)
  }

  cells <- grid$cells[, needed, drop = FALSE]

  # Step 3: Every species the candidate mapped
  jobs <- lapply(spatial_jobs(candidate_config), function(job) {
    list(run = job$label, taxon = job$taxon, species = job$species)
  })

  if (length(jobs) == 0) {
    stop("The candidate has no species to compare.", call. = FALSE)
  }

  draws <- list(
    candidate = prediction_draw_counts(candidate_config$out_dir),
    baseline = prediction_draw_counts(baseline_out_dir)
  )

  cat("Comparing ", length(jobs), " species' maps with ", baseline,
      " (", stat, "; ", paste(scenarios, collapse = ", "), ")\n",
      sep = "")

  out <- compare_map_set(
    jobs, baseline, scenarios, candidate_config$pipeline_dir,
    baseline_pipeline_dir, cells, stat, strata, zones, weights,
    draws
  )

  # Step 4: Say what did not compare, and any draw mismatch, once
  species_rows <- unique(out$comparison[, c("taxon", "species",
                                            "scenario", "status",
                                            "note")])
  missed <- species_rows[status != "ok"]

  if (nrow(missed) > 0) {
    message(
      "Not compared (", nrow(missed), "):\n  ",
      paste0(missed$species, " ", missed$scenario, ": ",
             missed$status, ". ", missed$note, collapse = "\n  ")
    )
  }

  if (any(grepl("different numbers of fitted draws",
                species_rows$note))) {
    warning(
      "The two experiments' maps come from different numbers of ",
      "fitted draws; see `note`. Compare like with like before ",
      "reading the result.",
      call. = FALSE
    )
  }

  # Step 5: Write
  if (write) {
    tables <- file.path(candidate_config$out_dir, "tables")
    dir.create(tables, recursive = TRUE, showWarnings = FALSE)
    fwrite(out$comparison, file.path(tables, "map_comparison.csv"),
           na = "")
    fwrite(out$zonal, file.path(tables, "map_comparison_zonal.csv"),
           na = "")
    fwrite(out$summary,
           file.path(tables, "map_comparison_summary.csv"), na = "")
  }

  invisible(out)
}

# 8. map_compare_step() ----

#' A Step That Compares an Experiment's Maps with Its Baseline's
#'
#' For run_experiment()'s `steps`. Opt-in: an experiment that maps
#' adds it, and run_experiment() itself is unchanged. It runs
#' compare_map_predictions() and, with `figures`,
#' write_map_comparison_figures(). It skips, with a message, when
#' prediction is off, there is no baseline, or the baseline has
#' no maps (run the baseline with prediction enabled first).
#'
#' @param figures Logical. Also draw the figures (about 3 s a
#'   species).
#' @param figure_species Character or NULL. Species to draw;
#'   NULL for every species compared.
#' @param ... Passed to compare_map_predictions(), e.g.
#'   `baseline`, `stat`, `scenarios`, `strata`, `zones`,
#'   `weights`, `baseline_pipeline_dir`. Checked when the step is
#'   made, so a typo fails before anything is fitted.
#' @return A function(config, results) for `steps`; it returns
#'   `results` with `map_comparison` added (compare_map_set()'s
#'   tables) when it ran.
#'
#' @example # Example usage of the function
#' # results <- run_experiment(
#' #   config, steps = list(map_compare = map_compare_step())
#' # )
map_compare_step <- function(figures = TRUE, figure_species = NULL,
                             ...) {
  settings <- list(...)
  allowed <- setdiff(names(formals(compare_map_predictions)),
                     c("candidate_config", "write"))
  unknown <- setdiff(names(settings), allowed)

  if (length(settings) > 0 &&
        (is.null(names(settings)) || any(!nzchar(names(settings))))) {
    stop("map_compare_step(): name every setting in `...`.",
         call. = FALSE)
  }

  if (length(unknown) > 0) {
    stop("map_compare_step(): unknown setting(s): ",
         paste(unknown, collapse = ", "), ". It takes ",
         paste(allowed, collapse = ", "), ".", call. = FALSE)
  }

  force(figures)
  force(figure_species)

  function(config, results) {
    # Step 1: Skip, saying why, when there is nothing to compare
    if (!isTRUE(config$prediction$enabled)) {
      message("Map comparison: prediction is off; skipped.")
      return(results)
    }

    baseline <- settings$baseline %||% config$baseline

    if (is.null(baseline)) {
      message("Map comparison: no baseline; skipped.")
      return(results)
    }

    baseline_maps <- settings$baseline_pipeline_dir %||%
      experiment_baseline_dirs(config, baseline)$pipeline_dir

    if (!dir.exists(file.path(baseline_maps, "predictions"))) {
      message(
        "Map comparison: ", baseline, " has no maps in ",
        baseline_maps, ". Run it with prediction enabled first; ",
        "skipped."
      )
      return(results)
    }

    # Step 2: The tables, then the figures
    cat("\n== map comparison with ", baseline, " ==\n", sep = "")
    settings$baseline <- baseline
    out <- do.call(compare_map_predictions,
                   c(list(candidate_config = config), settings))

    if (isTRUE(figures)) {
      write_map_comparison_figures(
        config,
        species = figure_species,
        baseline = baseline,
        scenario = (settings$scenarios %||% "current")[1],
        stat = settings$stat %||% "median_draw",
        baseline_pipeline_dir = baseline_maps
      )
    }

    results$map_comparison <- out
    results
  }
}

# End of script ----
