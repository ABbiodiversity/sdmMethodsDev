# ---
# title: Tests - Spatial Prediction Rules
# author: Brendan Casey
# created: 2026-10-27
# inputs: none; the loaded framework
# outputs: none; testthat results
# notes:
#   - The rules of harness/predict_spatial.R that do not need the
#     grid: settings checks, the class-map lookup, v2's links, the
#     single-region rules, the season pooling, and the saving,
#     naming and clearing of what the predict step reads. The
#     full port is checked against v2's scripts by exp_000's
#     04_compare_predictions.R.
#   - Run through 1_code/tests/run_tests.R.
# ---

test_that("prediction_config() checks its settings", {
  expect_false(prediction_config()$enabled)
  expect_equal(prediction_config(draws = c(3, 1, 1))$draws, c(1L, 3L))
  expect_error(prediction_config(draws = "mean"), "draws")
  expect_error(prediction_config(scenarios = "future"), "scenarios")
  expect_error(prediction_config(caps_from = "grid"), "caps_from")
  expect_error(prediction_config(extent = list("a")), "extent")
  expect_equal(prediction_config(extent = "parity_test")$extent,
               "parity_test")
  expect_match(prediction_label(prediction_config()), "off")
})

test_that("`regions` limits only the species it lists", {
  regions <- data.frame(
    taxon = c("mite", "mammal"),
    species = c("Trhypochthonius.tectorum", "Moose"),
    region = c("south", "north")
  )
  expect_equal(prediction_config(regions = regions)$regions, regions)
  expect_error(prediction_config(regions = regions[, 1:2]),
               "regions")
  expect_error(prediction_config(regions = "v3"), "regions")
  # The default is v2's published regions; NULL maps every region
  expect_equal(prediction_config()$regions, "v2")
  expect_match(prediction_label(prediction_config(enabled = TRUE)),
               "regions v2 published")
  expect_match(
    prediction_label(prediction_config(enabled = TRUE,
                                       regions = NULL)),
    "every fitted region"
  )
  expect_match(
    prediction_label(prediction_config(enabled = TRUE,
                                       regions = regions)),
    "regions as listed for 2 species"
  )

  expect_equal(mapped_regions(regions, "mite",
                              "Trhypochthonius.tectorum"), "south")
  # A season run matches its pooled name
  expect_equal(mapped_regions(regions, "mammal", "Moose_Summer"),
               "north")
  # Unlisted species and no table map every fitted region
  expect_null(mapped_regions(regions, "mite",
                             "Ceratozetes.gracilis"))
  expect_null(mapped_regions(NULL, "mite",
                             "Trhypochthonius.tectorum"))
})

test_that("\"v2\" reads the regions v2 published", {
  skip_if_not(
    file.exists(file.path(v2_results_dir(check = FALSE),
                          "abmiexplorer", "v2_results.csv")),
    "v2 results not reachable"
  )

  expect_equal(mapped_regions("v2", "mite",
                              "Trhypochthonius.tectorum"), "south")
  expect_setequal(mapped_regions("v2", "mammal", "Moose_Winter"),
                  c("north", "south"))
})

test_that("every mapped spec's spatial settings validate", {
  for (key in names(standard_specs())) {
    spatial <- standard_specs()[[key]]$spatial
    expect_false(is.null(spatial))
    expect_length(check_spatial_spec(spatial), 0)
  }

  bad <- bird_spec()$spatial
  bad$link <- "probit"
  expect_match(check_spatial_spec(bad), "link")
})

test_that("class values follow the map, averaging and fixing", {
  map <- data.frame(
    region = "north",
    grid_class = c("A", "B", "C", "D"),
    model_class = c("a", "b1;b2", "", "missing"),
    engine_class = "",
    fixed_value = c(NA, NA, -10000, NA)
  )
  values <- class_values(map, c("A", "B", "C", "D", "E"),
                         c(a = 1, b1 = 2, b2 = 4))

  # Mean of the listed terms; a fixed value; dropped otherwise
  expect_equal(unname(values), c(1, 3, -10000, NA, NA))
})

test_that("the logit inverse is v2's binomial()$linkinv", {
  inv <- inverse_link("logit")
  eps <- .Machine$double.eps
  expect_equal(inv(-50), eps / (1 + eps))
  expect_equal(inv(0.3), stats::plogis(0.3))
  expect_equal(inverse_link("log")(-1e6), .Machine$double.eps)
})

test_that("single-region species follow each taxon's rule", {
  ctx <- list(cells = data.frame(
    wN = c(1, 0.5, 0), wS = c(0, 0.5, 1),
    NrName = c("Boreal", "Parkland", "Grassland")
  ))
  north <- c(1, 2, 3)

  # Birds: the missing region is zero, then blended
  zero <- combine_regions(north, NULL, ctx,
                          list(single_region = "zero"), NA)
  expect_equal(zero, c(1, 1, 0))

  # Mammals: unblended, NA where the weight is zero
  na <- combine_regions(north, NULL, ctx,
                        list(single_region = "na"), NA)
  expect_equal(na, c(1, 2, NA))

  # Plants: unblended, NA outside the region's natural regions
  mask <- combine_regions(
    north, NULL, ctx,
    list(single_region = "na_by_nr",
         region_mask = list(north = ~ NrName != "Grassland")),
    NA
  )
  expect_equal(mask, c(1, 2, NA))
})

test_that("seasons pool as v2 averages its .all tables", {
  one <- function(pa, aspen, clim) {
    list("1" = list(
      boot = 1L,
      climate = data.frame(term = "MAP", estimate = clim),
      regions = list(south = list(
        presence = c(Climate = pa, pAspen = aspen),
        total = c(Loamy = 2 * pa)
      )),
      models = list()
    ))
  }
  pooled <- pool_seasons(list(one(0.2, 0.6, 1), one(0.4, 0.8, 3)))
  presence <- pooled[["1"]]$regions$south$presence

  expect_equal(presence[["Climate"]], 0.3)
  expect_equal(
    presence[["pAspen"]],
    stats::plogis(mean(stats::qlogis(c(0.6, 0.8))))
  )
  expect_equal(pooled[["1"]]$climate$estimate, 2)

  # Saved objects cannot be averaged as tables: each season's set
  # is kept for the engine paths
  expect_length(pooled[["1"]]$seasons, 2)
  expect_length(season_sets(pooled[["1"]]), 2)
  expect_length(season_sets(one(0.2, 0.6, 1)[["1"]]), 1)
})

test_that("the hurdle spec must name all three tables", {
  bad <- mammal_spec()$spatial
  bad$habitat_stages <- bad$habitat_stages[c("presence", "total")]
  expect_match(check_spatial_spec(bad), "abundance")
})

test_that("the cell sample leaves the session's seed as it was", {
  saved <- if (exists(".Random.seed", envir = globalenv())) {
    get(".Random.seed", envir = globalenv())
  }
  on.exit(if (!is.null(saved)) {
    assign(".Random.seed", saved, envir = globalenv())
  })
  cells <- data.frame(wN = rep(c(0, 0.5, 1), each = 20))

  if (exists(".Random.seed", envir = globalenv())) {
    rm(".Random.seed", envir = globalenv())
  }
  sample_cells_for_draws(cells, 9L, 1L)
  expect_false(exists(".Random.seed", envir = globalenv(),
                      inherits = FALSE))

  set.seed(99)
  before <- get(".Random.seed", envir = globalenv())
  sample_cells_for_draws(cells, 9L, 1L)
  expect_identical(get(".Random.seed", envir = globalenv()), before)
})

test_that("model folders map back to the species' own names", {
  dir <- withr::local_tempdir()
  dir.create(file.path(dir, "Carex_sp"))
  writeLines("Carex sp", file.path(dir, "Carex_sp", "species.txt"))
  dir.create(file.path(dir, "Moss_x"))
  dir.create(file.path(dir, "AMRO"))

  expect_setequal(
    model_species(dir, known = c("Moss x", "AMRO")),
    c("Carex sp", "Moss x", "AMRO")
  )
})

test_that("a species' earlier outputs are cleared before mapping", {
  root <- withr::local_tempdir()
  config <- list(
    pipeline_dir = file.path(root, "pipe"),
    out_dir = file.path(root, "out"),
    prediction = list(scenarios = "current")
  )
  job <- list(species = "AMRO", label = "bird")
  rds_dir <- file.path(config$pipeline_dir, "predictions", "bird")
  map_dir <- file.path(config$out_dir, "maps", "bird")
  dir.create(rds_dir, recursive = TRUE)
  dir.create(file.path(map_dir, "png"), recursive = TRUE)
  stale <- c(
    file.path(rds_dir, "AMRO__current.rds"),
    file.path(map_dir, "AMRO__current__median_draw.tif"),
    file.path(map_dir, "png", "AMRO__current__mean.png")
  )
  kept <- c(
    file.path(rds_dir, "AMRO2__current.rds"),
    file.path(map_dir, "AMRO2__current__median_draw.tif")
  )
  file.create(c(stale, kept))

  clear_species_outputs(job, config)
  expect_false(any(file.exists(stale)))
  expect_true(all(file.exists(kept)))
})

test_that("a saved stage keeps its predictor but not its data", {
  dir <- withr::local_tempdir()
  make <- function() {
    data <- data.frame(x = stats::runif(2e5))
    slope <- 2
    selection_result(
      fit = NULL, coefficients = NULL, ic_table = NULL,
      predict = function(newdata, type = "link") newdata$x * slope
    )
  }
  selected <- make()
  selected$parts <- list(presence = make(), abundance = make())

  path <- save_stage_model(selected, file.path(dir, "A_b"), "A b",
                           1L, "habitat")
  saved <- readRDS(path)

  # The 1.6 MB frame is left behind; only `slope` is carried
  expect_lt(file.size(path), 2e5)
  expect_setequal(ls(environment(saved$predict)), "slope")
  expect_equal(saved$predict(data.frame(x = 3)), 6)
  expect_equal(saved$parts$abundance$predict(data.frame(x = 1)), 2)
  expect_equal(readLines(file.path(dir, "A_b", "species.txt")),
               "A b")
})

test_that("an extent names its cells", {
  cells <- data.frame(Col = 1:5, Easting = 1:5 * 10,
                      Northing = 1:5 * 10, LufName = "x")
  expect_equal(extent_cells(cells, list(Col = 2:3)), 2:3)
  expect_equal(extent_cells(cells, list(bbox = c(0, 25, 0, 100))),
               1:2)
  expect_error(extent_cells(cells, list(Foo = 1)), "not a grid")
  expect_equal(extent_label(list(Col = 300:400)), "Col=300:400")
})

# End of script ----
