# ---
# title: Tests - Storing Runs on the Share
# author: Brendan Casey
# created: 2026-12-11
# inputs: none; a fake share under tempdir()
# outputs: none; testthat results
# notes:
#   - harness/run_store.R: where a run writes (run_store_dirs()),
#     where a baseline is read (baseline_dirs()), sealing
#     (publish_run()) and copying a local run
#     (publish_local_run()). SDM_RUNS_ROOT points every one at
#     a temporary folder, so nothing touches ABMI-DATA2.
#   - Run through 1_code/tests/run_tests.R.
# ---

# A fake share and project, with SDM_RUNS_ROOT set until the
# calling test ends
fake_share <- function(env = parent.frame()) {
  root <- tempfile("share_")
  project <- tempfile("project_")
  dir.create(root)
  dir.create(project)
  withr::local_envvar(
    SDM_RUNS_ROOT = root, SDM_EXP_000_PARITY_V2 = "",
    .local_envir = env
  )
  list(root = root, project = project)
}

# A minimal complete run: a store file and the metric summary
write_fake_run <- function(pipeline_dir, out_dir) {
  dir.create(file.path(pipeline_dir, "bird"), recursive = TRUE)
  dir.create(file.path(out_dir, "tables"), recursive = TRUE)
  writeLines("species,boot\nAMRO,1",
             file.path(pipeline_dir, "bird", "metrics.csv"))
  writeLines("taxon,metric\nbird,oob_auc",
             file.path(out_dir, "tables", "metric_summary.csv"))
  writeLines("# record", file.path(out_dir, "run_record.md"))
}

# 1. Where a run writes ----

test_that("a run writes locally without a version", {
  dirs <- run_store_dirs("exp_000_parity_v2", NULL, "proj")
  expect_equal(dirs$pipeline_dir,
               file.path("proj", "2_pipeline", "exp_000_parity_v2"))
  expect_equal(dirs$out_dir,
               file.path("proj", "3_output", "exp_000_parity_v2"))
  expect_null(dirs$version)
})

test_that("a versioned run writes to the share, never sealed", {
  share <- fake_share()
  dirs <- run_store_dirs("exp_000_parity_v2", "2026-12-14",
                         share$project)
  run_dir <- file.path(share$root, "exp_000_parity_v2", "2026-12-14")
  expect_equal(dirs$pipeline_dir, file.path(run_dir, "2_pipeline"))
  expect_equal(dirs$out_dir, file.path(run_dir, "3_output"))

  expect_error(run_store_dirs("exp_000_parity_v2", "14 Dec"),
               "must be a date")

  dir.create(run_dir, recursive = TRUE)
  writeLines("path,bytes,md5", file.path(run_dir, "checksums.csv"))
  expect_error(run_store_dirs("exp_000_parity_v2", "2026-12-14"),
               "never written again")
})

test_that("an unreachable share stops a versioned run", {
  withr::local_envvar(SDM_RUNS_ROOT = tempfile("absent_"))
  expect_error(run_store_dirs("exp_000_parity_v2", "2026-12-14"),
               "not reachable")
})

# 2. Where a baseline is read ----

test_that("an unpinned baseline is read locally", {
  dirs <- baseline_dirs("exp_009_test", "proj")
  expect_equal(dirs$out_dir, file.path("proj", "3_output",
                                       "exp_009_test"))
})

test_that("the pinned baseline must be complete and sealed", {
  share <- fake_share()
  version <- sdm_published_runs$versions[["exp_000_parity_v2"]]
  run_dir <- file.path(share$root, "exp_000_parity_v2", version)

  expect_error(baseline_dirs("exp_000_parity_v2"), "not found")

  write_fake_run(file.path(run_dir, "2_pipeline"),
                 file.path(run_dir, "3_output"))
  expect_error(baseline_dirs("exp_000_parity_v2"), "not sealed")

  writeLines("path,bytes,md5", file.path(run_dir, "checksums.csv"))
  dirs <- baseline_dirs("exp_000_parity_v2")
  expect_equal(normalizePath(dirs$out_dir),
               normalizePath(file.path(run_dir, "3_output")))
  expect_match(dirs$label, paste0("published ", version))
})

test_that("the environment variable reads a local copy", {
  share <- fake_share()
  copy <- tempfile("copy_")
  write_fake_run(file.path(copy, "2_pipeline"),
                 file.path(copy, "3_output"))
  withr::local_envvar(SDM_EXP_000_PARITY_V2 = copy)

  # Unsealed is fine for a copy someone pointed at
  dirs <- baseline_dirs("exp_000_parity_v2")
  expect_equal(normalizePath(dirs$pipeline_dir),
               normalizePath(file.path(copy, "2_pipeline")))
  expect_match(dirs$label, "local copy")
})

test_that("a config's resolved baseline is reused", {
  config <- list(
    baseline = "exp_000_parity_v2", project_root = "proj",
    baseline_store = list(pipeline_dir = "p", out_dir = "o",
                          label = "x")
  )
  expect_equal(experiment_baseline_dirs(config)$out_dir, "o")
  expect_equal(
    experiment_baseline_dirs(config, "exp_009_test")$out_dir,
    file.path("proj", "3_output", "exp_009_test")
  )
})

# 3. Sealing and copying ----

test_that("publish_run() seals a share run once", {
  share <- fake_share()
  dirs <- run_store_dirs("exp_000_parity_v2", "2026-12-14",
                         share$project)
  config <- list(id = "exp_000_parity_v2",
                 project_root = share$project,
                 pipeline_dir = dirs$pipeline_dir,
                 out_dir = dirs$out_dir)

  expect_error(publish_run(config), "incomplete")

  write_fake_run(dirs$pipeline_dir, dirs$out_dir)
  # The fake project is no git repository: every summary copies
  suppressWarnings(capture.output(publish_run(config)))

  sums <- data.table::fread(file.path(dirs$run_dir, "checksums.csv"))
  expect_setequal(sums$path, c("2_pipeline/bird/metrics.csv",
                               "3_output/tables/metric_summary.csv",
                               "3_output/run_record.md"))
  expect_true(all(nchar(sums$md5) == 32))
  expect_true(file.exists(file.path(dirs$run_dir,
                                    "publish_record.md")))
  expect_true(file.exists(file.path(
    share$project, "3_output", "exp_000_parity_v2", "tables",
    "metric_summary.csv"
  )))

  expect_error(publish_run(config), "Already sealed")
  expect_error(run_store_dirs("exp_000_parity_v2", "2026-12-14"),
               "never written again")
})

test_that("publish_local_run() copies, verifies and seals", {
  share <- fake_share()
  local <- run_store_dirs("exp_000_parity_v2", NULL, share$project)
  write_fake_run(local$pipeline_dir, local$out_dir)

  capture.output(target <- publish_local_run(
    "exp_000_parity_v2", "2026-12-11", share$project,
    remove_local = TRUE
  ))

  expect_true(dir.exists(target))
  expect_false(dir.exists(paste0(target, ".partial")))
  expect_true(file.exists(file.path(target, "2_pipeline", "bird",
                                    "metrics.csv")))
  expect_true(file.exists(file.path(target, "checksums.csv")))
  expect_false(dir.exists(local$pipeline_dir))
  expect_true(dir.exists(local$out_dir))

  expect_error(
    publish_local_run("exp_000_parity_v2", "2026-12-11",
                      share$project),
    "No complete local run|never written again|Already exists"
  )
})
