# ---
# title: Tests - Map-Comparison Figures
# author: Brendan Casey
# created: 2026-12-10
# inputs: none; temporary map files under tempdir()
# outputs: none; testthat results
# notes:
#   - harness/map_plots.R: each figure builds on the synthetic
#     grid of helper-map_compare.R (smoke tests: the plot is made
#     and ggplot2 can build it), and the data it is drawn from is
#     right.
#   - write_map_comparison_figures() needs the real grid; it is
#     checked by drawing exp_000 against itself.
#   - Run through 1_code/tests/run_tests.R.
# ---

# 1. Fixtures ----

# The 20 x 20 lattice fake_cells() numbers its cells on
fake_lattice <- function() {
  terra::rast(nrows = 20, ncols = 20, xmin = 0, xmax = 20000,
              ymin = 0, ymax = 20000, crs = "EPSG:3400")
}

builds <- function(plot) {
  expect_s3_class(plot, "ggplot")
  expect_no_error(built <- ggplot2::ggplot_build(plot))
  invisible(built)
}

fake_comparison <- function(dirs) {
  cells <- fake_cells()
  x <- baseline_values()
  y <- x + ifelse(wn_band(cells$wN) == "north", 0.1, -0.02)
  write_fake_map(dirs$baseline, "bird", "AMRO", x)
  write_fake_map(dirs$candidate, "bird", "AMRO", y)
  compare_map_set(
    list(list(run = "bird", taxon = "bird", species = "AMRO")),
    "exp_base", "current", dirs$candidate, dirs$baseline, cells,
    "median_draw", c("wn_band", "NrName"), c("NrName", "LufName"),
    NULL, list(candidate = NULL, baseline = NULL)
  )
}

# 2. Data ----

test_that("map_comparison_cells() lines both maps up by cell", {
  dirs <- fresh_dirs("plot_cells")
  cells <- fake_cells()
  x <- baseline_values()
  y <- x * 1.5
  flipped <- cells[rev(seq_len(nrow(cells))), ]
  write_fake_map(dirs$baseline, "bird", "AMRO", x)
  write_fake_map(dirs$candidate, "bird", "AMRO", rev(y),
                 cells = flipped)

  one <- map_comparison_cells(dirs$candidate, dirs$baseline, "bird",
                              "AMRO", cells = cells)
  at <- match(one$LinkID, cells$LinkID)
  expect_equal(one$x, x[at])
  expect_equal(one$y, y[at])
  expect_equal(one$d, one$y - one$x)
  expect_equal(one$wn_band, wn_band(cells$wN[at]))
  expect_equal(one$NrName, cells$NrName[at])

  write_fake_map(dirs$candidate, "bird", "YEWA", x,
                 settings = fake_settings(caps_from = "extent"))
  write_fake_map(dirs$baseline, "bird", "YEWA", x)
  expect_error(
    map_comparison_cells(dirs$candidate, dirs$baseline, "bird",
                         "YEWA", cells = cells),
    "caps_from"
  )
})

test_that("collect_map_comparisons() binds experiments", {
  root <- file.path(tempdir(), "map_plots_collect")
  unlink(root, recursive = TRUE)
  expect_equal(nrow(collect_map_comparisons(root)), 0L)

  for (id in c("exp_001_a", "exp_002_b")) {
    dir.create(file.path(root, id, "tables"), recursive = TRUE)
    fwrite(data.table(species = "AMRO", md = 1),
           file.path(root, id, "tables", "map_comparison.csv"))
  }

  both <- collect_map_comparisons(root)
  expect_equal(both$experiment, c("exp_001_a", "exp_002_b"))
  expect_equal(names(both)[1], "experiment")
})

# 3. Figures ----

test_that("the histogram builds, on both axes", {
  skip_if_not_installed("ggplot2")
  set.seed(3)
  d <- stats::rnorm(500, 0.1, 0.5)

  built <- builds(plot_difference_histogram(d, title = "AMRO"))
  lines <- built$data[[3]]$xintercept
  expect_equal(lines, mean(d), tolerance = 1e-10)
  builds(plot_difference_histogram(c(d, NA), pseudo_log = TRUE))
  builds(plot_difference_histogram(rep(0, 10)))
  expect_error(plot_difference_histogram(NA_real_), "No differences")
})

test_that("the difference map builds, greys small cells, writes", {
  skip_if_not_installed("ggplot2")
  skip_if_not_installed("terra")
  set.seed(4)
  cells <- fake_cells()
  d <- stats::rnorm(nrow(cells))
  d[1:5] <- NA
  tif <- file.path(tempdir(), "map_plots_difference.tif")
  unlink(tif)

  built <- builds(plot_difference_map(
    d, cells$cell, negligible = 0.5, lattice = fake_lattice(),
    tif = tif, title = "AMRO"
  ))
  # Every mapped cell is drawn; the negligible ones in grey
  drawn <- built$data[[1]]
  expect_equal(nrow(drawn), sum(!is.na(d)))
  expect_equal(sum(drawn$fill == map_plot_colours()$negligible),
               sum(abs(d) < 0.5, na.rm = TRUE))
  expect_true(file.exists(tif))
  expect_equal(
    as.numeric(terra::values(terra::rast(tif)))[cells$cell][6:10],
    d[6:10], tolerance = 1e-6
  )

  # Without a threshold every cell is coloured; limits are kept
  plot <- plot_difference_map(d, cells$cell, limits = c(-3, 3),
                              lattice = fake_lattice())
  built <- builds(plot)
  expect_length(built$data, 1)
  expect_equal(plot$scales$get_scales("fill")$limits, c(-3, 3))

  expect_error(plot_difference_map(d, cells$cell[-1],
                                   lattice = fake_lattice()),
               "differ in length")
})

test_that("the scatter builds a panel and a fit per band", {
  skip_if_not_installed("ggplot2")
  cells <- fake_cells()
  x <- baseline_values()
  y <- 2 * x + 0.01

  built <- builds(plot_map_scatter(x, y, wn_band(cells$wN)))
  expect_setequal(levels(built$layout$layout$band),
                  c("north", "blend", "south"))
  # The fitted lines are the exact slope of y on x
  fit_layer <- built$data[[3]]
  expect_equal(unique(round(fit_layer$slope, 10)), 2)
  expect_equal(unique(round(fit_layer$intercept, 10)), 0.01)

  builds(plot_map_scatter(x, y))
  expect_error(plot_map_scatter(x, y[-1]), "differ in length")
})

test_that("the component and zonal charts build", {
  skip_if_not_installed("ggplot2")
  out <- fake_comparison(fresh_dirs("plot_charts"))

  two <- rbind(
    cbind(experiment = "exp_001", out$comparison),
    cbind(experiment = "exp_002", out$comparison)
  )
  built <- builds(plot_map_components(two))
  # Three components per experiment, summing to its MAD
  bars <- built$data[[1]]
  expect_equal(nrow(bars), 6L)
  expected_mad <- out$comparison[stratification == "wn_band"]$mad
  expect_equal(max(bars$ymax), expected_mad, tolerance = 1e-10)
  builds(plot_map_components(two, stratification = "none"))
  expect_error(plot_map_components(out$comparison), "experiment")
  expect_error(plot_map_components(two, stratification = "x"),
               "No compared rows")

  built <- builds(plot_zonal_contributions(out$zonal, "NrName"))
  bars <- built$data[[1]]
  expect_equal(nrow(bars), 4L)
  # A bar runs from 0 to its value, either way
  expect_equal(sum(bars$xmin + bars$xmax), unique(
    out$comparison[stratification == "none" &
                     scale == "response"]$md
  ), tolerance = 1e-10)
  builds(plot_zonal_contributions(out$zonal, "LufName",
                                  measure = "mad_contribution"))
  expect_error(plot_zonal_contributions(out$zonal, "Nope"),
               "No zonal rows")
  expect_error(plot_zonal_contributions(out$zonal, measure = "md"),
               "measure")
})
