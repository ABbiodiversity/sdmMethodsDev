# ---
# title: Maps of v2's Published Coefficients (Experiment 000)
# author: Brendan Casey
# created: 2026-12-10
# inputs:
#   - v2's published coefficients (v2_results.csv, the pinned
#     ABMIexploreR copy) and the harness's own coefficient sets,
#     as 04_compare_predictions.R reads them
# outputs:
#   - 2_pipeline/exp_000_parity_v2/v2_published/predictions/<run>/
#     <species>__<scenario>.rds, written by 04's model check
# notes:
#   - Shared by 04_compare_predictions.R (which builds the v2 maps
#     for its model check and saves them) and
#     05_compare_maps_to_v2.R (which compares exp_000's maps with
#     them using the harness's map comparison, map_compare.R).
#     Each step runs in its own environment, so the definitions
#     live here rather than in either script.
#   - published_set() moved here unchanged from
#     04_compare_predictions.R on 2026-12-10.
#   - The saved v2 map has the structure of the predict step's map
#     files (write_species_prediction()), so read_map_prediction()
#     and check_map_alignment() read it as they read any
#     experiment's map. It is stored under the same statistic
#     names as the harness map it is compared with
#     ("median_draw"), though it is not a draw: it is v2's
#     published coefficients, the median of each term over v2's
#     draws for birds and plants and v2's single fit for mammals.
#     `chosen_draw` is 0 and `source` says so.
# ---

# 1. Setup ----

## 1.1 Load packages ----
library(data.table) # tables (version: 1.18.0)

# 2. published_set() ----

#' v2's Published Coefficients as a Harness Coefficient Set
#'
#' Each term of the harness's own set (the template) takes v2's
#' published value under the same name or v2's label for it:
#' plant_v2_term_labels() for plants; for birds, TreedFenR to
#' TreedFen8 read v2's single TreedFen. A term v2 does not
#' publish is left out.
#'
#' @param template A coefficient set (harness names), draw 1.
#' @param published The species' rows of v2_results.csv.
#' @param taxon Character.
#' @return A coefficient set, `boot` 0.
#'
#' @example # Example usage of the function
#' # published_set(sets[["1"]], v2_rows, "bird")
published_set <- function(template, published, taxon) {
  plant <- taxon %in% c("bryophyte", "lichen", "mite",
                        "vascular_plant")

  lookup <- function(terms, rows) {
    values <- stats::setNames(rows$v2_median, rows$term)

    stats::setNames(vapply(terms, function(t) {
      candidates <- c(
        t,
        if (plant) plant_v2_term_labels(t)$v2_term,
        if (taxon == "bird" && grepl("^TreedFen[R1-8]$", t)) {
          "TreedFen"
        }
      )
      hit <- candidates[candidates %in% names(values)]
      if (length(hit) == 0) NA_real_ else values[[hit[1]]]
    }, numeric(1)), terms)
  }

  climate <- published[published$stage == "climate", ]

  regions <- lapply(names(template$regions), function(region) {
    table <- template$regions[[region]]
    rows <- published[published$stage == "habitat" &
                        published$region == region, ]

    if (is.list(table)) {
      out <- lapply(names(table), function(part) {
        v <- lookup(names(table[[part]]), rows[rows$part == part, ])
        v[!is.na(v)]
      })
      stats::setNames(out, names(table))
    } else {
      v <- lookup(names(table), rows)
      v[!is.na(v)]
    }
  })
  names(regions) <- names(template$regions)

  # A region v2 publishes nothing for is one v2 did not model, so
  # v2's single-region rule applies, not a map of zeros
  published_regions <- unique(
    published$region[published$stage == "habitat"]
  )
  regions <- regions[names(regions) %in% published_regions]

  list(
    boot = 0L,
    climate = data.frame(term = climate$term,
                         estimate = climate$v2_median),
    regions = regions,
    models = list()
  )
}

# 3. v2_published_dir() ----

#' Where exp_000 Keeps Its Maps of v2's Published Coefficients
#'
#' Laid out as an experiment's pipeline folder, so
#' read_map_prediction() reads it.
#'
#' @param config exp_000's experiment_config().
#' @return Character.
#'
#' @example # Example usage of the function
#' # v2_published_dir(config)
v2_published_dir <- function(config) {
  file.path(config$pipeline_dir, "v2_published")
}

# 4. write_v2_published_map() ----

#' Save One Species' Map of v2's Published Coefficients
#'
#' @param job The prediction job (spatial_jobs()).
#' @param scenario Character.
#' @param v2_map A predict_draw() result for the published set.
#' @param out A prediction_context() of the output cells.
#' @param stat_names Character. The statistic names to store the map
#'   under: those of the harness map it will be compared with.
#' @param config exp_000's experiment_config().
#' @param grid From load_spatial_grid().
#' @return The path written, invisibly.
#'
#' @example # Example usage of the function
#' # write_v2_published_map(job, "current", v2_map, out,
#' #                        "median_draw", config, grid)
write_v2_published_map <- function(job, scenario, v2_map, out,
                                   stat_names, config, grid) {
  dir <- file.path(v2_published_dir(config), "predictions",
                   job$label)
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  path <- file.path(dir, paste0(safe_name(job$species), "__",
                                scenario, ".rds"))

  saveRDS(
    list(
      species = job$species,
      run = job$label,
      runs = vapply(job$members, `[[`, character(1), "run"),
      scenario = scenario,
      grid = grid$label,
      LinkID = out$cells$LinkID,
      cell = out$cells$cell,
      chosen_draw = 0L,
      source = "v2 published coefficients",
      climate = v2_map$climate,
      north = v2_map$north,
      south = v2_map$south,
      maps = stats::setNames(
        rep(list(v2_map$combined), length(stat_names)), stat_names
      ),
      caps = c(climate = v2_map$climate_cap,
               final = v2_map$final_cap),
      settings = unclass(config$prediction)
    ),
    path
  )

  invisible(path)
}

# End of script ----
