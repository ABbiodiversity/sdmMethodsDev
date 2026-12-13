# ---
# title: Store Experiment Runs on ABMI-DATA2
# author: Brendan Casey
# created: 2026-12-11
# inputs:
#   - a run's 2_pipeline/ and 3_output/ folders, local or on the
#     share
#   - SDM_RUNS_ROOT, optional, a folder to use instead of
#     sdm_published_runs$root
#   - SDM_EXP_000_PARITY_V2, optional, a folder holding a copy of
#     the baseline (2_pipeline/ and 3_output/) to read instead
# outputs:
#   on the share (//ABMI-DATA2/science/sdmMethodsDev, beside
#   0_data/), for each published run:
#     <root>/<id>/<version>/2_pipeline/  the result stores, maps
#     <root>/<id>/<version>/3_output/    tables, figures, maps
#     <root>/<id>/<version>/checksums.csv, publish_record.md
# notes:
#   - The baseline (exp_000) is large at every species, is the
#     reference every experiment compares with, and is costly to
#     rerun. So a full baseline run writes straight to the share
#     (run_store_dirs()), keeping local disk free; is sealed
#     with checksums when done (publish_run()); and is read from
#     there by every experiment, on any machine (baseline_dirs()).
#   - sdm_published_runs$versions pins the version experiments
#     compare with, as sdm_published$versions pins the datasets.
#     A sealed version is never written again: run a new one and
#     move the pin.
#   - An experiment not listed here (e.g. one experiment used as
#     another's baseline) is still read from the local
#     2_pipeline/<id> and 3_output/<id>.
#   - publish_local_run() copies a run made locally to the share,
#     e.g. a run made before this file existed.
# ---

# 1. Setup ----

## 1.1 Load packages ----
library(data.table) # checksums writing (version: 1.18.0)

## 1.2 The pinned runs ----
# Runs sit beside the published datasets (0_data/), not in
# them. The marker is a file every complete run holds.
sdm_published_runs <- list(
  root = "//ABMI-DATA2/science/sdmMethodsDev",
  versions = c(
    # 2026-12-11: 14 species (species.csv), 100 draws
    exp_000_parity_v2 = "2026-12-11"
  ),
  env = c(
    exp_000_parity_v2 = "SDM_EXP_000_PARITY_V2"
  ),
  marker = "3_output/tables/metric_summary.csv"
)

# 2. runs_root() ----

#' The Share Folder Runs Are Stored Under
#'
#' @return Character. SDM_RUNS_ROOT when set, otherwise
#'   sdm_published_runs$root.
#'
#' @example # Example usage of the function
#' # runs_root()
runs_root <- function() {
  Sys.getenv("SDM_RUNS_ROOT", unset = sdm_published_runs$root)
}

# 3. run_store_dirs() ----

#' Where a Run Writes Its Stores and Outputs
#'
#' Local by default. With a `version`, the run goes straight to
#' the share, under <root>/<id>/<version>/, so the run never
#' fills local disk and the share copy is the backup.
#'
#' @param id Character. The experiment's id.
#' @param version Character or NULL. A version, YYYY-MM-DD, to
#'   write on the share; NULL for 2_pipeline/<id> and
#'   3_output/<id>. A version already sealed by publish_run() is
#'   refused; an unsealed one is continued.
#' @param project_root Character. The repository root.
#' @return A list: `pipeline_dir`, `out_dir`, `version` and
#'   `run_dir` (the version folder, NULL when local).
#'
#' @example # Example usage of the function
#' # store <- run_store_dirs("exp_000_parity_v2", "2026-12-14")
#' # store$pipeline_dir
run_store_dirs <- function(
  id,
  version = NULL,
  project_root = getOption("sdm.project_root", ".")
) {
  # Step 1: Local, as every experiment did before
  if (is.null(version)) {
    return(list(
      pipeline_dir = file.path(project_root, "2_pipeline", id),
      out_dir = file.path(project_root, "3_output", id),
      version = NULL,
      run_dir = NULL
    ))
  }

  # Step 2: A dated version on a reachable share
  if (!is.character(version) || length(version) != 1L ||
        !grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", version)) {
    stop("`version` must be a date, YYYY-MM-DD.", call. = FALSE)
  }

  root <- runs_root()

  if (!dir.exists(root)) {
    stop(
      "The share is not reachable:\n  ", root,
      "\nConnect to the ABMI network (or VPN), or set the ",
      "version to NULL to write locally.",
      call. = FALSE
    )
  }

  # Step 3: Never into a sealed version
  run_dir <- file.path(root, id, version)

  if (file.exists(file.path(run_dir, "checksums.csv"))) {
    stop(
      id, " ", version, " is published and never written again:",
      "\n  ", run_dir, "\nSet a new version to run again.",
      call. = FALSE
    )
  }

  list(
    pipeline_dir = file.path(run_dir, "2_pipeline"),
    out_dir = file.path(run_dir, "3_output"),
    version = version,
    run_dir = run_dir
  )
}

# 4. baseline_dirs() ----

#' Where a Baseline's Stores and Outputs Are Read From
#'
#' A run pinned in sdm_published_runs is read from the share, or
#' from the folder its environment variable names; any other
#' experiment from the local 2_pipeline/<id> and 3_output/<id>.
#'
#' @param id Character. The baseline's id.
#' @param project_root Character. The repository root.
#' @param check Logical. Stop when a pinned run is unreachable
#'   or unsealed.
#' @return A list: `pipeline_dir`, `out_dir` and `label` (for
#'   messages and the run record).
#'
#' @example # Example usage of the function
#' # baseline_dirs("exp_000_parity_v2")$out_dir
baseline_dirs <- function(
  id,
  project_root = getOption("sdm.project_root", "."),
  check = TRUE
) {
  # Step 1: Not pinned: the local folders
  if (!id %in% names(sdm_published_runs$versions)) {
    return(list(
      pipeline_dir = file.path(project_root, "2_pipeline", id),
      out_dir = file.path(project_root, "3_output", id),
      label = paste0("local (", id, ")")
    ))
  }

  # Step 2: A folder named by the environment variable, then the
  # pinned version
  from_env <- Sys.getenv(sdm_published_runs$env[[id]], unset = "")
  version <- sdm_published_runs$versions[[id]]
  run_dir <- if (nzchar(from_env)) {
    from_env
  } else {
    file.path(runs_root(), id, version)
  }
  run_dir <- sub(
    "^[\\\\/]{2}", "//",
    normalizePath(run_dir, winslash = "/", mustWork = FALSE)
  )

  # Step 3: Complete, and for the share copy, sealed
  if (isTRUE(check)) {
    marker <- file.path(run_dir, sdm_published_runs$marker)

    if (!dir.exists(run_dir)) {
      stop(
        "Baseline ", id, " not found:\n  ", run_dir,
        "\nConnect to the ABMI network (or VPN), set ",
        sdm_published_runs$env[[id]], " to a local copy, or ",
        "set `baseline = NULL`.",
        call. = FALSE
      )
    }

    if (!file.exists(marker)) {
      stop("Not a complete run of ", id, " (no ",
           sdm_published_runs$marker, "):\n  ", run_dir,
           call. = FALSE)
    }

    if (!nzchar(from_env) &&
          !file.exists(file.path(run_dir, "checksums.csv"))) {
      stop(
        "Baseline ", id, " ", version, " is not sealed; finish ",
        "the run with publish_run() before pinning it:\n  ",
        run_dir,
        call. = FALSE
      )
    }
  }

  list(
    pipeline_dir = file.path(run_dir, "2_pipeline"),
    out_dir = file.path(run_dir, "3_output"),
    label = if (nzchar(from_env)) {
      paste0("local copy (", run_dir, ")")
    } else {
      paste0("published ", version, " (", run_dir, ")")
    }
  )
}

## 4.1 experiment_baseline_dirs() ----

#' A Config's Baseline Folders
#'
#' The folders experiment_config() resolved for the config's own
#' baseline, or baseline_dirs() for any other.
#'
#' @param config An experiment_config().
#' @param baseline Character. A baseline's id.
#' @return A list, as baseline_dirs().
#'
#' @example # Example usage of the function
#' # experiment_baseline_dirs(config, config$baseline)$out_dir
experiment_baseline_dirs <- function(config,
                                     baseline = config$baseline) {
  if (identical(baseline, config$baseline) &&
        !is.null(config$baseline_store)) {
    return(config$baseline_store)
  }

  baseline_dirs(baseline, config$project_root)
}

# 5. Sealing a run ----

## 5.1 write_run_checksums() ----

#' List Every File in a Run Folder with Its Size and md5
#'
#' @param run_dir Character. The run's version folder.
#' @param md5 Logical. Hash every file. Over the network this
#'   reads the whole run back (minutes per GB on VPN); FALSE
#'   records sizes only, which check presence and size later.
#' @return A data.table, `path`, `bytes`, `md5`, written to
#'   run_dir/checksums.csv.
#'
#' @example # Example usage of the function
#' # write_run_checksums(store$run_dir)
write_run_checksums <- function(run_dir, md5 = TRUE) {
  rel <- list.files(run_dir, recursive = TRUE, all.files = TRUE)
  rel <- setdiff(rel, c("checksums.csv", "publish_record.md"))

  sums <- data.table(
    path = rel,
    bytes = file.size(file.path(run_dir, rel)),
    md5 = if (isTRUE(md5)) {
      unname(tools::md5sum(file.path(run_dir, rel)))
    } else {
      NA_character_
    }
  )

  fwrite(sums, file.path(run_dir, "checksums.csv"), na = "")
  sums
}

## 5.2 write_publish_record() ----

#' Record When, by Whom and from Which Commit a Run Was Sealed
#'
#' @param run_dir Character. The run's version folder.
#' @param id,version Character. The run.
#' @param sums The checksums, from write_run_checksums().
#' @param from Character. Where the run was made.
#' @param project_root Character. The repository root, for git.
#' @return The record's path, invisibly.
#'
#' @example # Example usage of the function
#' # write_publish_record(run_dir, id, version, sums, run_dir)
write_publish_record <- function(run_dir, id, version, sums, from,
                                 project_root = ".") {
  git <- function(...) {
    tryCatch(
      system2("git", c("-C", shQuote(project_root), ...),
              stdout = TRUE, stderr = FALSE),
      error = function(e) character(0),
      warning = function(w) character(0)
    )
  }
  commit <- git("rev-parse", "HEAD")
  dirty <- length(git("status", "--porcelain")) > 0

  path <- file.path(run_dir, "publish_record.md")
  writeLines(c(
    paste0("# ", id, " ", version),
    "",
    paste0("- Published: ", format(Sys.time(), "%Y-%m-%d %H:%M")),
    paste0("- By: ", Sys.info()[["user"]]),
    paste0("- From: ", from),
    paste0(
      "- Commit: ", if (length(commit)) commit[1] else "unknown",
      if (dirty) " (with uncommitted changes)" else ""
    ),
    paste0("- Files: ", nrow(sums), ", ",
           round(sum(sums$bytes) / 1e6, 1), " MB"),
    paste0("- md5: ", if (all(is.na(sums$md5))) "not computed"
           else "every file"),
    paste0("- R: ", R.version.string),
    "",
    "Made by the sdmMethodsDev harness and sealed by",
    "harness/run_store.R. Never edited after publishing;",
    "checksums.csv lists every file."
  ), path)

  invisible(path)
}

## 5.3 copy_tracked_summaries() ----

#' Copy a Share Run's Committed Summaries into 3_output/<id>
#'
#' The repository keeps each experiment's small summaries
#' (run_record.md, report.md and the tables .gitignore lets
#' through) so experiments can be compared from git alone. A run
#' on the share has them there; this copies them back.
#'
#' @param out_dir Character. The run's 3_output folder (share).
#' @param id Character. The experiment's id.
#' @param project_root Character. The repository root.
#' @return Character. The local files written, invisibly.
#'
#' @example # Example usage of the function
#' # copy_tracked_summaries(store$out_dir, "exp_000_parity_v2")
copy_tracked_summaries <- function(out_dir, id, project_root = ".") {
  rel <- c(
    intersect(c("run_record.md", "report.md"), list.files(out_dir)),
    file.path("tables",
              list.files(file.path(out_dir, "tables"), "\\.csv$"))
  )
  local <- file.path("3_output", id, rel)

  # Only what git tracks; `git check-ignore` prints the ignored
  ignored <- tryCatch(
    suppressWarnings(system2(
      "git", c("-C", shQuote(project_root), "check-ignore", local),
      stdout = TRUE, stderr = FALSE
    )),
    error = function(e) NULL
  )

  if (is.null(ignored)) {
    warning("git not found; copying every summary table.",
            call. = FALSE)
    ignored <- character(0)
  }

  keep <- !local %in% ignored
  targets <- file.path(project_root, local[keep])

  for (i in seq_along(targets)) {
    dir.create(dirname(targets[i]), recursive = TRUE,
               showWarnings = FALSE)
    file.copy(file.path(out_dir, rel[keep][i]), targets[i],
              overwrite = TRUE, copy.date = TRUE)
  }

  invisible(targets)
}

## 5.4 publish_run() ----

#' Seal a Run Written to the Share
#'
#' Call after run_experiment() returns, so the run record is in
#' the folder. Writes checksums.csv and publish_record.md, then
#' copies the committed summaries to 3_output/<id>. Afterwards
#' run_store_dirs() refuses the version; move the pin in
#' sdm_published_runs to make experiments compare with it.
#'
#' @param config The experiment_config() the run used, with
#'   `pipeline_dir` and `out_dir` from run_store_dirs().
#' @param md5 Logical. Passed to write_run_checksums().
#' @return Character. The sealed version folder, invisibly.
#'
#' @example # Example usage of the function
#' # publish_run(config)
publish_run <- function(config, md5 = TRUE) {
  # Step 1: A run on the share, with both folders in one version
  run_dir <- dirname(config$pipeline_dir)

  if (!identical(run_dir, dirname(config$out_dir)) ||
        basename(config$pipeline_dir) != "2_pipeline" ||
        basename(config$out_dir) != "3_output") {
    stop("Not a share run; give the config run_store_dirs()'s ",
         "folders.", call. = FALSE)
  }

  if (file.exists(file.path(run_dir, "checksums.csv"))) {
    stop("Already sealed:\n  ", run_dir, call. = FALSE)
  }

  if (!file.exists(file.path(run_dir, sdm_published_runs$marker))) {
    stop("Run incomplete (no ", sdm_published_runs$marker, "):\n  ",
         run_dir, call. = FALSE)
  }

  # Step 2: Seal
  cat("Sealing ", run_dir, if (md5) " (hashing every file)", "\n",
      sep = "")
  sums <- write_run_checksums(run_dir, md5 = md5)
  write_publish_record(run_dir, config$id, basename(run_dir), sums,
                       from = run_dir,
                       project_root = config$project_root)

  # Step 3: The committed summaries, into the repository
  copied <- copy_tracked_summaries(config$out_dir, config$id,
                                   config$project_root)

  cat(
    "Sealed: ", nrow(sums), " files, ",
    round(sum(sums$bytes) / 1e9, 2), " GB.\n",
    "Copied ", length(copied), " summaries to 3_output/",
    config$id, "/ for git.\n",
    "To compare experiments with it, set sdm_published_runs",
    "$versions[[\"", config$id, "\"]] to \"", basename(run_dir),
    "\" in 1_code/harness/run_store.R.\n",
    sep = ""
  )

  invisible(run_dir)
}

# 6. publish_local_run() ----

#' Copy a Locally Made Run to the Share as a Sealed Version
#'
#' Copies 2_pipeline/<id> and 3_output/<id> to
#' <root>/<id>/<version>.partial/, checks every md5 on the share,
#' writes checksums.csv and publish_record.md, then renames the
#' folder, so readers never see a half copy.
#'
#' @param id Character. The experiment's id.
#' @param version Character. The version to create, YYYY-MM-DD.
#' @param project_root Character. The repository root.
#' @param remove_local Logical. Delete 2_pipeline/<id> once the
#'   share copy is verified. 3_output/<id> stays: git tracks part
#'   of it.
#' @return Character. The published folder, invisibly.
#'
#' @example # Example usage of the function
#' # publish_local_run("exp_000_parity_v2", "2026-12-11")
publish_local_run <- function(
  id,
  version,
  project_root = getOption("sdm.project_root", "."),
  remove_local = FALSE
) {
  # Step 1: A complete local run and a new version
  local <- c(
    `2_pipeline` = file.path(project_root, "2_pipeline", id),
    `3_output` = file.path(project_root, "3_output", id)
  )

  if (!file.exists(file.path(local[["3_output"]], "tables",
                             "metric_summary.csv"))) {
    stop("No complete local run of ", id, " (no ",
         "3_output/", id, "/tables/metric_summary.csv).",
         call. = FALSE)
  }

  target <- run_store_dirs(id, version, project_root)$run_dir
  partial <- paste0(target, ".partial")

  if (dir.exists(target)) {
    stop("Already exists on the share:\n  ", target, call. = FALSE)
  }

  if (dir.exists(partial)) {
    stop("A previous copy did not finish:\n  ", partial,
         "\nDelete it, then run this again.", call. = FALSE)
  }

  # Step 2: Every file, under its share path
  files <- rbindlist(lapply(names(local), function(part) {
    rel <- list.files(local[[part]], recursive = TRUE,
                      all.files = TRUE)
    rel <- rel[basename(rel) != ".gitkeep"]
    data.table(from = file.path(local[[part]], rel),
               path = file.path(part, rel))
  }))
  files[, bytes := file.size(from)]
  files[, md5 := unname(tools::md5sum(from))]

  cat(id, ": ", nrow(files), " files, ",
      round(sum(files$bytes) / 1e9, 2), " GB -> ", target, "\n",
      sep = "")

  # Step 3: Copy, then check the share copy
  for (i in seq_len(nrow(files))) {
    to <- file.path(partial, files$path[i])
    dir.create(dirname(to), recursive = TRUE, showWarnings = FALSE)

    if (!file.copy(files$from[i], to, copy.date = TRUE)) {
      stop("Copy failed: ", files$from[i], call. = FALSE)
    }
  }

  copied <- unname(tools::md5sum(file.path(partial, files$path)))
  bad <- is.na(copied) | copied != files$md5

  if (any(bad)) {
    stop("md5 mismatch on the share; ", partial, " left for ",
         "inspection:\n  ",
         paste(head(files$path[bad], 10), collapse = "\n  "),
         call. = FALSE)
  }

  # Step 4: Seal and make visible
  sums <- files[, .(path, bytes, md5)]
  fwrite(sums, file.path(partial, "checksums.csv"))
  write_publish_record(partial, id, version, sums,
                       from = normalizePath(project_root,
                                            winslash = "/"),
                       project_root = project_root)

  if (!file.rename(partial, target)) {
    stop("Could not rename ", partial, " to ", target,
         call. = FALSE)
  }

  # Step 5: Free the local pipeline folder, if asked
  if (isTRUE(remove_local)) {
    unlink(local[["2_pipeline"]], recursive = TRUE)
    cat("Removed ", local[["2_pipeline"]], "\n", sep = "")
  }

  cat("Published ", target, "\n", sep = "")
  invisible(target)
}

# End of script ----
