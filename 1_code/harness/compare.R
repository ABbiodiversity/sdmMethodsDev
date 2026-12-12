# ---
# title: Compare an Experiment Against a Baseline
# author: Brendan Casey
# created: 2026-10-03
# inputs:
#   in each experiment's out_dir/tables/:
#     - metric_summary.csv (collect_results())
# outputs:
#   in the candidate's out_dir/tables/:
#     - comparison_metrics.csv: one row per species and metric
#   the per-taxon, region and metric summary is returned (and
#   printed by run_experiment()) but not written
# notes:
#   - Rows match on taxon, region, season, part, species and
#     metric, not run name; differences are in medians over draws.
#   - Defaults to out-of-bag metrics: in-sample metrics flatter
#     flexible methods.
#   - Warns when the two sides hold different draw counts. Judge
#     noise from `share_better` and the p10-p90 bands.
#   - The join drops species or metrics only one side holds. It
#     warns, with names, about species only the candidate holds
#     and metrics only one side holds; species only the baseline
#     holds (a subset experiment) get a one-line count.
# ---

# 1. Setup ----

## 1.1 Load packages ----
library(data.table) # keyed joins (version: 1.18.0)

# 2. better_direction() ----

#' Which Way Is Better for a Metric
#'
#' A direction given at registration (register_metric()) wins;
#' otherwise the built-in table below.
#'
#' @param metric Character vector of metric names, with or
#'   without an `insample_` or `oob_` prefix.
#' @return Character vector: "higher", "lower", "toward_one" or
#'   "none" (prevalence, n: not a measure of fit).
#'
#' @example # Example usage of the function
#' # better_direction(c("oob_auc", "oob_rmse"))
better_direction <- function(metric) {
  base <- sub("^(insample_|oob_)", "", metric)

  built_in <- ifelse(
    base %in% c("rmse"), "lower",
    ifelse(
      base %in% c("calibration_slope"), "toward_one",
      ifelse(base %in% c("prevalence", "n"), "none", "higher")
    )
  )

  registered <- vapply(base, function(one) {
    if (!one %in% registered_names("metric")) {
      return(NA_character_)
    }
    get_method("metric", one, entry = TRUE)$direction %||%
      NA_character_
  }, character(1), USE.NAMES = FALSE)

  ifelse(is.na(registered), built_in, registered)
}

## 2.1 default_compare_metrics() ----

#' The Metrics an Experiment Is Compared on by Default
#'
#' Out-of-bag fit metrics: in-sample metrics flatter flexible
#' methods.
#'
#' @return A character vector of prefixed metric names.
#'
#' @example # Example usage of the function
#' # default_compare_metrics()
default_compare_metrics <- function() {
  c(
    "oob_auc", "oob_deviance_explained", "oob_rmse",
    "oob_spearman", "oob_calibration_slope"
  )
}

## 2.2 warn_unmatched() ----

#' Warn About Species the Baseline Lacks
#'
#' compare_experiments() joins on species, so a species only one
#' side holds leaves the comparison. The two sides differ in kind:
#' - Candidate only: the baseline failed or never fitted a species
#'   the experiment did, so the experiment cannot be judged on it.
#'   This warns, with names and a count.
#' - Baseline only: usually the experiment fits a subset (the full
#'   baseline holds every species), so this is only a one-line
#'   message with the count. A species that failed in the
#'   experiment is in its own run_log.csv.
#'
#' @param baseline,candidate data.tables of metric summary rows,
#'   already filtered to the compared metrics.
#' @param keys Character vector of the columns that identify a
#'   species (taxon, region, season, part, species).
#' @param show Integer. Names listed before the rest are counted
#'   only.
#' @return Invisibly, a list of the unmatched keys per side.
#'
#' @example # Example usage of the function
#' # warn_unmatched(baseline, candidate,
#' #                c("taxon", "region", "season", "part",
#' #                  "species"))
warn_unmatched <- function(baseline, candidate, keys, show = 10) {
  base_keys <- unique(baseline[, keys, with = FALSE])
  cand_keys <- unique(candidate[, keys, with = FALSE])

  only <- list(
    baseline = fsetdiff(base_keys, cand_keys),
    candidate = fsetdiff(cand_keys, base_keys)
  )

  # One readable label per species: taxon/region[/season][/part]:
  # species, skipping the empty season and part most taxa have
  label <- function(rows) {
    parts <- rows[, c("taxon", "region", "season", "part"),
                  with = FALSE]
    prefix <- apply(parts, 1, function(x) {
      paste(x[nzchar(x) & !is.na(x)], collapse = "/")
    })
    paste0(prefix, ": ", rows$species)
  }

  # A subset experiment against a full baseline is the normal
  # case, so the baseline's extra species are counted, not named
  n_base_only <- nrow(only$baseline)
  if (n_base_only > 0) {
    message(
      n_base_only, " baseline species are not in this experiment; ",
      "compared on the ", nrow(fintersect(base_keys, cand_keys)),
      " both hold."
    )
  }

  rows <- only$candidate
  if (nrow(rows) > 0) {
    names_shown <- utils::head(label(rows), show)
    more <- nrow(rows) - length(names_shown)

    warning(
      "Species the baseline lacks are left out of the comparison.\n",
      nrow(rows), " species only in the candidate: ",
      paste(names_shown, collapse = ", "),
      if (more > 0) paste0(" and ", more, " more") else "",
      call. = FALSE
    )
  }

  invisible(only)
}

# 3. compare_experiments() ----

#' Compare an Experiment's Summaries Against a Baseline's
#'
#' @param candidate_dir Character. The experiment's out_dir.
#' @param baseline_dir Character. The baseline's out_dir, e.g.
#'   3_output/exp_000_parity_v2.
#' @param metrics Character vector of metrics to compare, or NULL
#'   for the out-of-bag fit metrics.
#' @param write Logical. Write `metrics` to
#'   `candidate_dir/tables/comparison_metrics.csv`.
#' @return A list of data frames: `metrics` (per species) and
#'   `summary` (per taxon, region and metric).
#'
#' @example # Example usage of the function
#' # compare_experiments("3_output/exp_001_brt",
#' #                     "3_output/exp_000_parity_v2")
compare_experiments <- function(
  candidate_dir,
  baseline_dir,
  metrics = NULL,
  write = TRUE
) {
  read_summary <- function(dir, name) {
    path <- file.path(dir, "tables", paste0(name, ".csv"))

    if (!file.exists(path)) {
      return(NULL)
    }

    rows <- fread(path, na.strings = "")
    # Season and part are empty for most taxa; a join needs them
    # equal, not missing
    for (column in c("season", "part")) {
      if (column %in% names(rows)) {
        rows[[column]] <- ifelse(
          is.na(rows[[column]]), "", as.character(rows[[column]])
        )
      }
    }
    rows
  }

  keys <- c("taxon", "region", "season", "part", "species")
  values <- c("n", "median", "p10", "p90")

  # Step 1: Model fit, per species and metric
  metrics <- metrics %||% default_compare_metrics()

  candidate <- read_summary(candidate_dir, "metric_summary")
  baseline <- read_summary(baseline_dir, "metric_summary")

  if (is.null(candidate) || is.null(baseline)) {
    stop(
      "Both experiments need tables/metric_summary.csv; run their ",
      "collect step first.",
      call. = FALSE
    )
  }

  # The mean and sd ride along where both experiments have them;
  # a baseline summarized before they were added lacks them
  values <- c(values, intersect(
    c("mean", "sd"), intersect(names(candidate), names(baseline))
  ))

  pick <- function(rows) {
    rows[metric %in% metrics, c(keys, "metric", values), with = FALSE]
  }

  baseline <- pick(baseline)
  candidate <- pick(candidate)

  # The join keeps only species both experiments hold; name the
  # candidate's unmatched species and count the baseline's
  warn_unmatched(baseline, candidate, keys)

  # The same holds for a metric: one that only one experiment
  # computed would leave the comparison without notice
  metric_sides <- list(
    baseline = setdiff(unique(baseline$metric), candidate$metric),
    candidate = setdiff(unique(candidate$metric), baseline$metric)
  )
  metric_lines <- vapply(names(metric_sides), function(side) {
    found <- metric_sides[[side]]
    if (length(found) == 0) {
      return(NA_character_)
    }
    paste0("only in the ", side, ": ", paste(found, collapse = ", "))
  }, character(1))
  metric_lines <- metric_lines[!is.na(metric_lines)]

  if (length(metric_lines) > 0) {
    warning(
      "Metrics missing from one experiment are left out of the ",
      "comparison.\n", paste(metric_lines, collapse = "\n"),
      call. = FALSE
    )
  }

  joined <- merge(
    baseline, candidate,
    by = c(keys, "metric"), suffixes = c("_baseline", "_candidate")
  )

  joined[, difference := median_candidate - median_baseline]
  joined[, direction := better_direction(metric)]
  joined[, better := data.table::fcase(
    direction == "higher", median_candidate > median_baseline,
    direction == "lower", median_candidate < median_baseline,
    direction == "toward_one",
    abs(median_candidate - 1) < abs(median_baseline - 1),
    default = NA
  )]

  # Step 2: Per taxon, region and metric. Draw counts as doubles:
  # median() keeps an odd-sized group's integer, and data.table
  # needs one type across groups.
  summary <- joined[, list(
    species = .N,
    draws_baseline = as.numeric(stats::median(n_baseline,
                                              na.rm = TRUE)),
    draws_candidate = as.numeric(stats::median(n_candidate,
                                               na.rm = TRUE)),
    median_baseline = stats::median(median_baseline, na.rm = TRUE),
    median_candidate = stats::median(median_candidate, na.rm = TRUE),
    median_difference = stats::median(difference, na.rm = TRUE),
    share_better = mean(better, na.rm = TRUE)
  ), by = c("taxon", "region", "season", "part", "metric")]

  # A band from 5 draws is not comparable with one from 100, so a
  # mismatch is said out loud rather than left in a column
  mismatched <- summary[draws_baseline != draws_candidate]

  if (nrow(mismatched) > 0) {
    warning(
      "The two experiments hold different numbers of draws (",
      paste(unique(mismatched$draws_baseline), collapse = ", "),
      " in the baseline, ",
      paste(unique(mismatched$draws_candidate), collapse = ", "),
      " here). Compare like with like before reading the result.",
      call. = FALSE
    )
  }

  out <- list(
    metrics = as.data.frame(joined),
    summary = as.data.frame(summary)
  )

  if (write) {
    tables_dir <- file.path(candidate_dir, "tables")
    dir.create(tables_dir, recursive = TRUE, showWarnings = FALSE)
    fwrite(
      out$metrics,
      file.path(tables_dir, "comparison_metrics.csv"),
      na = ""
    )
  }

  out
}

# End of script ----
