# ---
# title: Tests - Resuming a Stopped Fit
# author: Brendan Casey
# created: 2026-12-13
# inputs: none; the loaded framework, and the test dataset for
#   the last check (skipped when it cannot be reached)
# outputs: none; testthat results
# notes:
#   - A species writes a done marker (its log and fit settings)
#     when it finishes; run_specs(resume = TRUE) keeps marked
#     species and fits the rest (harness/run_model.R section 7).
#   - The last check stops a two-species run after its first
#     species and resumes it: the stores and log must equal those
#     of an uninterrupted run.
#   - Run through 1_code/tests/run_tests.R, which loads the
#     framework and sets `data_dir`.
# ---

# 1. Done markers ----

# A stand-in for a prepare_spec() result: only the fields the
# markers read
fake_prepared <- function(root, iterations = 1:5) {
  list(
    shard_dir = file.path(root, "_shards"),
    iterations = iterations,
    base_seed = 20260909L,
    unit_predictions = "none",
    save_models = FALSE
  )
}

test_that("a done marker returns the log it was written with", {
  root <- file.path(tempdir(), "resume_marker")
  unlink(root, recursive = TRUE)
  on.exit(unlink(root, recursive = TRUE))

  p <- fake_prepared(root)
  log <- data.frame(
    taxon = "lichen", species = "sp.one", region = "north",
    boot = 1:5, status = "ok", note = NA_character_,
    stringsAsFactors = FALSE
  )

  expect_null(read_done_marker(p, "sp.one"))

  write_done_marker(p, "sp.one", log)
  expect_identical(read_done_marker(p, "sp.one")$log, log)
  expect_false(file.exists(paste0(done_marker_path(p, "sp.one"),
                                  ".tmp")))

  # A species with no log (in no region) is still marked done
  write_done_marker(p, "sp.two", NULL)
  marker <- read_done_marker(p, "sp.two")
  expect_false(is.null(marker))
  expect_null(marker$log)
})

test_that("a marker fitted with other settings is not trusted", {
  root <- file.path(tempdir(), "resume_settings")
  unlink(root, recursive = TRUE)
  on.exit(unlink(root, recursive = TRUE))

  p <- fake_prepared(root)
  write_done_marker(p, "sp.one", data.frame(boot = 1:5))

  expect_null(read_done_marker(fake_prepared(root, 1:100),
                               "sp.one"))

  other_seed <- p
  other_seed$base_seed <- 1L
  expect_null(read_done_marker(other_seed, "sp.one"))

  saving <- p
  saving$save_models <- TRUE
  expect_null(read_done_marker(saving, "sp.one"))
})

test_that("an unreadable marker means the species is refitted", {
  root <- file.path(tempdir(), "resume_broken")
  unlink(root, recursive = TRUE)
  on.exit(unlink(root, recursive = TRUE))

  p <- fake_prepared(root)
  path <- done_marker_path(p, "sp.one")
  dir.create(dirname(path), recursive = TRUE)
  writeLines("not an rds file", path)

  expect_null(read_done_marker(p, "sp.one"))
})

# 2. A stopped run, resumed ----

test_that("a resumed run equals one that never stopped", {
  skip_if_not(dir.exists(data_dir), "No test dataset")

  root <- file.path(tempdir(), "resume_run")
  unlink(root, recursive = TRUE)
  on.exit(unlink(root, recursive = TRUE))

  specs <- list(lichen = lichen_spec())
  species <- c(lichen = "Physcia.adscendens",
               lichen = "Cladonia.chlorophaea")
  args <- list(
    specs = specs, data_dir = data_dir, species = species,
    iterations = 1:2, boot_seed = 20260909L, workers = 1L,
    verbose = FALSE
  )

  # Step 1: Uninterrupted
  whole_dir <- file.path(root, "whole")
  whole_log <- do.call(run_specs,
                       c(args, pipeline_dir = whole_dir))

  # Step 2: Stopped after the first species. Its shards and
  # marker are written as a run would leave them, plus a stale
  # half-written shard for the second species.
  resumed_dir <- file.path(root, "resumed")
  p <- prepare_spec(
    spec = specs$lichen, key = "lichen", data_dir = data_dir,
    run_dir = file.path(resumed_dir, "lichen"), species = species,
    iterations = 1:2, boot_seed = 20260909L
  )
  fit_species("Physcia.adscendens", p)
  stale <- file.path(p$shard_dir, "north", "Cladonia.chlorophaea")
  dir.create(stale, recursive = TRUE)
  writeLines("stale,row", file.path(stale, "metrics.csv"))

  # Step 3: Resumed
  resumed_log <- do.call(
    run_specs, c(args, pipeline_dir = resumed_dir, resume = TRUE)
  )

  expect_identical(resumed_log, whole_log)
  expect_false(dir.exists(p$shard_dir))

  for (region in c("north", "south")) {
    for (what in c("coefficients", "metrics", "grid_predictions")) {
      a <- file.path(whole_dir, "lichen", region,
                     paste0(what, ".csv"))
      b <- file.path(resumed_dir, "lichen", region,
                     paste0(what, ".csv"))
      expect_identical(file.exists(a), file.exists(b))

      if (file.exists(a)) {
        expect_identical(readLines(b), readLines(a))
      }
    }
  }
})

# End of script ----
