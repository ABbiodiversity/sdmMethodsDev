# ---
# title: Tests - Comparing Saved Maps Between Experiments
# author: Brendan Casey
# created: 2026-12-10
# inputs: none; temporary map files under tempdir()
# outputs: none; testthat results
# notes:
#   - harness/map_compare.R sections 5-6: reading the predict
#     step's map files, the alignment checks, and the comparison
#     of every job, on a 20 x 20 synthetic grid. The files are
#     built as write_species_prediction() writes them.
#   - compare_map_predictions() itself needs a config and the
#     real grid; it is checked by comparing exp_000 with itself.
#   - Run through 1_code/tests/run_tests.R.
# ---

tol <- 1e-10

# 1. Fixtures ----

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

# 2. Reading ----

test_that("read_map_prediction() reads a saved map and its setup", {
  dirs <- fresh_dirs("read")
  cells <- fake_cells()
  x <- baseline_values()
  write_fake_map(dirs$baseline, "bird", "AMRO", x,
                 maps = list(median_draw = x, mean = x * 2))

  one <- read_map_prediction(dirs$baseline, "bird", "AMRO")
  expect_equal(one$values, x)
  expect_equal(one$LinkID, cells$LinkID)
  expect_equal(one$grid_version, "kgrid_test_v1")
  expect_equal(one$stats, c("median_draw", "mean"))
  expect_equal(read_map_prediction(dirs$baseline, "bird", "AMRO",
                                   stat = "mean")$values, x * 2)

  expect_error(read_map_prediction(dirs$baseline, "bird", "YEWA"),
               "No saved map")
  expect_error(
    read_map_prediction(dirs$baseline, "bird", "AMRO", stat = "sd"),
    "has median_draw, mean"
  )
})

test_that("grid_version() ignores the folder the grid is in", {
  expect_equal(grid_version("published kgrid_v1 (//a/kgrid_v1)"),
               "kgrid_v1")
  expect_equal(grid_version("published kgrid_v1 (Z:/b/kgrid_v1)"),
               "kgrid_v1")
  expect_equal(grid_version("local (D:/grids/my_grid)"),
               "local my_grid")
  expect_true(is.na(grid_version(NULL)))
})

test_that("wn_band() splits north, south and blend on wN", {
  expect_equal(wn_band(c(0, 1e-9, 0.5, 1 - 1e-9, 1)),
               c("south", "blend", "blend", "blend", "north"))
})

test_that("prediction_draw_counts() reads prediction_summary.csv", {
  out_dir <- file.path(tempdir(), "map_compare_counts")
  dir.create(file.path(out_dir, "tables"), recursive = TRUE,
             showWarnings = FALSE)
  fwrite(
    data.table(run = c("bird", "bird"), species = c("AMRO", "AMRO"),
               scenario = "current", stat = c("median_draw", "mean"),
               n_draws = 100),
    file.path(out_dir, "tables", "prediction_summary.csv")
  )
  counts <- prediction_draw_counts(out_dir)
  expect_equal(nrow(counts), 1L)
  expect_equal(counts$n_draws, 100)
  expect_null(prediction_draw_counts(file.path(tempdir(), "none")))
})

# 3. Alignment ----

test_that("check_map_alignment() catches every mismatch at once", {
  dirs <- fresh_dirs("align")
  x <- baseline_values()
  write_fake_map(dirs$baseline, "bird", "AMRO", x)
  base <- read_map_prediction(dirs$baseline, "bird", "AMRO")

  # Alike: nothing to report
  same <- check_map_alignment(base, base,
                              c(candidate = 100, baseline = 100))
  expect_length(same$problems, 0)
  expect_length(same$warnings, 0)

  # One mismatch at a time, each named
  one_change <- function(...) {
    changes <- list(...)
    candidate <- base
    for (k in names(changes)) {
      if (k %in% c("extent", "caps_from", "regions", "draws")) {
        candidate$settings[k] <- changes[k]
      } else {
        candidate[k] <- changes[k]
      }
    }
    check_map_alignment(candidate, base)$problems
  }

  expect_match(one_change(grid_version = "kgrid_test_v2"),
               "grid version")
  expect_match(one_change(scenario = "reference"), "scenario")
  expect_match(one_change(stat = "mean"), "statistic")
  expect_match(one_change(extent = list(LufName = "Red Deer")),
               "extent")
  expect_match(one_change(caps_from = "extent"), "caps_from")
  expect_match(one_change(regions = list(NULL)), "regions")
  expect_match(one_change(draws = "all"), "draw rule")
  expect_match(one_change(LinkID = base$LinkID[-1]),
               "cells differ: 400 \\(baseline\\) vs 399")

  # Several at once are all listed
  several <- one_change(scenario = "reference", caps_from = "extent",
                        draws = "all")
  expect_length(several, 3)

  # The same cells in another order are not a problem
  shuffled <- base
  shuffled$LinkID <- rev(base$LinkID)
  expect_length(check_map_alignment(shuffled, base)$problems, 0)

  # Different draw counts warn; unknown counts do not
  counts <- check_map_alignment(base, base,
                                c(candidate = 5, baseline = 100))
  expect_length(counts$problems, 0)
  expect_match(counts$warnings, "100 \\(baseline\\) vs 5")
  expect_length(
    check_map_alignment(base, base,
                        c(candidate = NA, baseline = 100))$warnings,
    0
  )
})

# 4. Comparing jobs ----

test_that("a map compared with itself has no difference", {
  dirs <- fresh_dirs("self")
  cells <- fake_cells()
  x <- baseline_values()
  write_fake_map(dirs$baseline, "bird", "AMRO", x)
  write_fake_map(dirs$candidate, "bird", "AMRO", x)

  out <- compare_map_set(
    list(list(run = "bird", taxon = "bird", species = "AMRO")),
    "exp_base", "current", dirs$candidate, dirs$baseline, cells,
    "median_draw", c("wn_band", "NrName"), "NrName", NULL,
    list(candidate = NULL, baseline = NULL)
  )
  rows <- out$comparison

  expect_equal(rows$stratification,
               c("none", "none", "wn_band", "NrName"))
  expect_equal(rows$scale, c("response", "log", "response",
                             "response"))
  expect_true(all(rows$status == "ok"))
  expect_true(all(rows$md[rows$scale == "response"] == 0))
  expect_true(all(rows$mad[rows$scale == "response"] == 0))
  expect_equal(rows$correlation, rep(1, 4), tolerance = tol)
  expect_equal(rows$slope, rep(1, 4), tolerance = tol)
  expect_equal(unique(rows$baseline), "exp_base")
})

test_that("a known change gives known metrics, in any cell order", {
  dirs <- fresh_dirs("known")
  cells <- fake_cells()
  x <- baseline_values()
  # The candidate adds 0.1 in the north band only, and stores its
  # cells in reverse order
  y <- x + ifelse(wn_band(cells$wN) == "north", 0.1, 0)
  flipped <- cells[rev(seq_len(nrow(cells))), ]
  write_fake_map(dirs$baseline, "bird", "AMRO", x)
  write_fake_map(dirs$candidate, "bird", "AMRO", rev(y),
                 cells = flipped)

  out <- compare_map_set(
    list(list(run = "bird", taxon = "bird", species = "AMRO")),
    "exp_base", "current", dirs$candidate, dirs$baseline, cells,
    "median_draw", c("wn_band", "NrName"),
    c("NrName", "LufName"), NULL,
    list(candidate = NULL, baseline = NULL)
  )
  rows <- out$comparison
  province <- rows[stratification == "none" & scale == "response"]
  by_band <- rows[stratification == "wn_band"]

  # Half the cells are north: md = mad = 0.05, all quantity
  expect_equal(province$md, 0.05, tolerance = tol)
  expect_equal(province$mad, 0.05, tolerance = tol)
  expect_equal(province$quantity, 0.05, tolerance = tol)
  expect_equal(province$allocation, 0, tolerance = tol)
  expect_equal(by_band$n_strata, 3L)

  expected <- map_difference(x, y, stratum = cells$NrName)[1, ]
  by_nr <- rows[stratification == "NrName"]
  expect_equal(by_nr$allocation_across, expected$allocation_across,
               tolerance = tol)

  # The zonal rows close on the provincial values
  zonal <- out$zonal
  for (v in c("NrName", "LufName")) {
    expect_equal(sum(zonal[zone_var == v]$md_contribution),
                 province$md, tolerance = tol)
    expect_equal(sum(zonal[zone_var == v]$mad_contribution),
                 province$mad, tolerance = tol)
  }

  # What each side was made with rides along
  expect_equal(province$final_cap_quantile_x, 0.99)
  expect_equal(province$chosen_draw_y, 7)
  expect_equal(province$max_y, max(y), tolerance = tol)
  expect_equal(province$grid, "kgrid_test_v1")
})

test_that("area weights use AreaKm2", {
  dirs <- fresh_dirs("weights")
  cells <- fake_cells()
  x <- baseline_values()
  y <- x * 1.2
  write_fake_map(dirs$baseline, "bird", "AMRO", x)
  write_fake_map(dirs$candidate, "bird", "AMRO", y)

  out <- compare_map_set(
    list(list(run = "bird", taxon = "bird", species = "AMRO")),
    "exp_base", "current", dirs$candidate, dirs$baseline, cells,
    "median_draw", character(0), character(0), "area",
    list(candidate = NULL, baseline = NULL)
  )
  expected <- map_difference(x, y, weights = cells$AreaKm2)
  expect_equal(out$comparison$md, expected$md, tolerance = tol)
  expect_true(all(out$comparison$weighted))
  expect_equal(nrow(out$zonal), 0L)
})

test_that("species that cannot be compared are rows with a status", {
  dirs <- fresh_dirs("status")
  cells <- fake_cells()
  x <- baseline_values()

  # AMRO: compared. YEWA: no candidate map. Moose: no baseline
  # map. Coyote: mapped with another draw rule.
  write_fake_map(dirs$baseline, "bird", "AMRO", x)
  write_fake_map(dirs$candidate, "bird", "AMRO", x * 0.9)
  write_fake_map(dirs$baseline, "bird", "YEWA", x)
  write_fake_map(dirs$candidate, "mammal", "Moose", x)
  write_fake_map(dirs$baseline, "mammal", "Coyote", x)
  write_fake_map(dirs$candidate, "mammal", "Coyote", x,
                 settings = fake_settings(draws = 1L))

  jobs <- list(
    list(run = "bird", taxon = "bird", species = "AMRO"),
    list(run = "bird", taxon = "bird", species = "YEWA"),
    list(run = "mammal", taxon = "mammal", species = "Moose"),
    list(run = "mammal", taxon = "mammal", species = "Coyote")
  )
  draws <- list(
    candidate = data.table(run = "bird", species = "AMRO",
                           scenario = "current", n_draws = 5),
    baseline = data.table(run = "bird", species = "AMRO",
                          scenario = "current", n_draws = 100)
  )

  out <- compare_map_set(
    jobs, "exp_base", "current", dirs$candidate, dirs$baseline,
    cells, "median_draw", "wn_band", "NrName", NULL, draws
  )
  status <- unique(out$comparison[, c("species", "status")])

  expect_equal(status$status[status$species == "AMRO"], "ok")
  expect_equal(status$status[status$species == "YEWA"],
               "no candidate map")
  expect_equal(status$status[status$species == "Moose"],
               "no baseline map")
  expect_equal(status$status[status$species == "Coyote"],
               "misaligned")
  expect_match(
    unique(out$comparison[species == "Coyote"]$note), "draw rule"
  )

  # The draw counts ride along, and their mismatch is noted
  amro <- out$comparison[species == "AMRO"]
  expect_equal(unique(amro$n_draws_x), 100)
  expect_equal(unique(amro$n_draws_y), 5)
  expect_true(all(grepl("different numbers of fitted draws",
                        amro$note)))

  # Only compared species are zoned and summarized
  expect_equal(unique(out$zonal$species), "AMRO")
  expect_equal(unique(out$summary$n_species), 1L)
  expect_true(all(c("md", "mad", "allocation_across") %in%
                    out$summary$metric))
})

test_that("the summary gives the median and range across species", {
  dirs <- fresh_dirs("summary")
  cells <- fake_cells()
  x <- baseline_values()
  shifts <- c(A = 0.1, B = 0.2, C = 0.6)

  for (sp in names(shifts)) {
    write_fake_map(dirs$baseline, "lichen", sp, x)
    write_fake_map(dirs$candidate, "lichen", sp, x + shifts[[sp]])
  }

  jobs <- lapply(names(shifts), function(sp) {
    list(run = "lichen", taxon = "lichen", species = sp)
  })
  out <- compare_map_set(
    jobs, "exp_base", "current", dirs$candidate, dirs$baseline,
    cells, "median_draw", character(0), character(0), NULL,
    list(candidate = NULL, baseline = NULL)
  )
  md <- out$summary[metric == "md" & scale == "response"]

  expect_equal(md$n_species, 3L)
  expect_equal(md$median, 0.2, tolerance = tol)
  expect_equal(c(md$min, md$max), c(0.1, 0.6), tolerance = tol)
  # The log row has no md
  expect_equal(nrow(out$summary[metric == "md" & scale == "log"]),
               0L)
})
