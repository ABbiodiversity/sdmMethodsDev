# ---
# title: Test Helpers - Fake Saved Maps
# author: Brendan Casey
# created: 2026-12-10
# inputs: none
# outputs: map files under tempdir(), written by the tests
# notes:
#   - Shared by test-map_compare_predictions.R and
#     test-map_plots.R: a 20 x 20 synthetic grid and map files
#     built as write_species_prediction() writes them.
#   - testthat sources helper-*.R before the tests.
# ---

fake_cells <- function() {
  n <- 400
  data.frame(
    LinkID = sprintf("L%04d", seq_len(n)),
    cell = seq_len(n),
    wN = rep(c(0, 0.25, 1, 1), length.out = n),
    AreaKm2 = c(rep(1, n - 20), rep(0.5, 20)),
    NrName = rep(c("Boreal", "Parkland", "Grassland", "Foothills"),
                 each = n / 4),
    NsrName = rep(sprintf("NSR %02d", 1:8), each = n / 8),
    LufName = rep(c("Lower Peace", "Red Deer"), length.out = n),
    stringsAsFactors = FALSE
  )
}

fake_settings <- function(...) {
  settings <- unclass(prediction_config(enabled = TRUE))
  changes <- list(...)
  # `[<-` keeps a NULL as a NULL entry
  settings[names(changes)] <- changes
  settings
}

write_fake_map <- function(pipeline_dir, run, species, values,
                           cells = fake_cells(),
                           scenario = "current",
                           settings = fake_settings(),
                           maps = NULL,
                           grid = paste(
                             "published kgrid_test_v1",
                             "(//server/kgrid_test_v1)"
                           ),
                           chosen = c(`7` = 7)) {
  dir <- file.path(pipeline_dir, "predictions", run)
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  saveRDS(
    list(
      species = species, run = run, runs = run,
      scenario = scenario, grid = grid,
      LinkID = cells$LinkID, cell = cells$cell,
      chosen_draw = chosen, draw_distance = NULL,
      climate = NULL, north = NULL, south = NULL,
      maps = maps %||% list(median_draw = values),
      caps = c(climate = 1.5, final = 0.99),
      settings = settings
    ),
    file.path(dir, paste0(safe_name(species), "__", scenario,
                          ".rds"))
  )
}

fresh_dirs <- function(tag) {
  root <- file.path(tempdir(), paste0("map_compare_", tag))
  unlink(root, recursive = TRUE)
  list(
    baseline = file.path(root, "baseline"),
    candidate = file.path(root, "candidate")
  )
}

baseline_values <- function(cells = fake_cells()) {
  set.seed(7)
  stats::rgamma(nrow(cells), 2, 10)
}

# End of script ----
