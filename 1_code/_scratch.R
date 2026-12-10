# ---
# title: Scratch Work
# author: Brendan Casey
# created: 2026-09-06
# inputs:
#   - ad hoc, temporary inputs as needed
# outputs:
#   - none by default
# notes:
#   Temporary workspace for testing, exploration, and one-off
#   tasks. Keep work grouped under dated headings and move any
#   durable code into the appropriate script or module.
#
#   Headings run three deep, so the Outline menu reads as a
#   day > task > step outline:
#     # YYYY-MM-DD ----  one per day of scratch work
#     ## Task ----       one per piece of work that day, named
#                        for what it does, not for the date
#     ### Step ----      stages within a task; the first is
#                        Setup, loading packages and data
#
#   Add new code under the current date heading, creating that
#   heading if the day does not have one yet. A day with only
#   one task still gets both a date and a task heading, so the
#   outline stays the same shape throughout.
# ---

# 2026-11-30 ----

## Plot exp_000 parity maps beside v2's ----
# Each exp_000 map (the predict step's median draw, read from
# 2_pipeline/exp_000_parity_v2/predictions/) next to the map of
# v2's published coefficients, drawn through the same predict
# step: layer B's v2 side in exp_000's 04_compare_predictions.R.
# v2's own saved map files are not in the repository, so this is
# the v2 map available here. Bryum.All has no published v2
# coefficients and is drawn alone.
# Output: one PNG per species in
# 2_pipeline/exp_000_parity_v2/scratch/parity_vs_v2/, and
# `parity_maps`, a list by species of both maps, for a closer look.

### Setup ----
source("1_code/harness/harness.R")
load_framework()

library(data.table) # tables (version: 1.18.0)
library(terra) # rasters and plotting (version: see sessionInfo())

# The pinned test dataset has no mammal province table; the local
# copy does (docs/prediction_design.md section 9)
Sys.setenv(SDM_TEST_DATASET = normalizePath("0_data/test_dataset"))

exp_dir <- "1_code/experiments/exp_000_parity_v2"

# exp_000's configuration, as run.R sets it, without running it.
# Only the stores, specs and prediction settings are read here.
config <- experiment_config(
  id = "exp_000_parity_v2",
  taxa = c("bryophyte", "lichen", "mite", "vascular_plant",
           "mammal_summer", "mammal_winter", "bird"),
  species = file.path(exp_dir, "species.csv"),
  n_bootstraps = 100,
  seed = 20260909,
  plant_bootstrap = "spatial_block",
  workers = 1,
  prediction = prediction_config(enabled = TRUE)
)

# published_set() lives in the exp_000 step script, whose body
# runs the whole comparison; evaluate only that one definition
step_exprs <- parse(file.path(exp_dir, "04_compare_predictions.R"))
is_published_set <- vapply(step_exprs, function(e) {
  is.call(e) && identical(e[[1]], as.name("<-")) &&
    identical(e[[2]], as.name("published_set"))
}, logical(1))
eval(step_exprs[[which(is_published_set)]])

v2 <- as.data.frame(fread(file.path(
  v2_results_dir(), "abmiexplorer", "v2_results.csv"
)))

# Every cell is computed and shown, as the exp_000 maps were
# (extent NULL, caps from the province)
grid <- load_spatial_grid(config$prediction$grid_dir)
all_rows <- seq_len(nrow(grid$cells))
full <- prediction_context(grid, all_rows, "current")
lattice <- sciSpatialR::ab_grid()

png_dir <- file.path(config$pipeline_dir, "scratch", "parity_vs_v2")
dir.create(png_dir, recursive = TRUE, showWarnings = FALSE)

### Build the v2 maps ----
# Same steps as layer B: the harness's draw-1 set is the template
# for published_set(), then predict_draw() with the species' caps
parity_maps <- list()

for (job in spatial_jobs(config)) {
  path <- file.path(
    config$pipeline_dir, "predictions", job$label,
    paste0(safe_name(job$species), "__current.rds")
  )

  if (!file.exists(path)) {
    message("No exp_000 map for ", job$species, "; skipped.")
    next
  }

  mapped <- readRDS(path)
  stopifnot(identical(mapped$LinkID, grid$cells$LinkID))

  published <- v2[v2$taxon == job$taxon &
                    v2$species == job$species, ]
  v2_map <- NULL

  if (nrow(published) > 0) {
    sets <- pool_seasons(lapply(job$members, member_draws,
                                config = config))
    v2_set <- published_set(sets[["1"]], published, job$taxon)
    v2_map <- predict_draw(v2_set, job, job$members[[1]], full,
                           full, all_rows, config)$combined
  }

  parity_maps[[job$species]] <- list(
    taxon = job$taxon,
    exp_000 = mapped$maps$median_draw,
    chosen_draw = mapped$chosen_draw,
    v2 = v2_map
  )
  cat(job$species, "done\n")
}

### Plot side by side ----
# Shared decile breaks across both maps, so a colour means the
# same value in each panel and skewed abundances still show their
# pattern. MAD and r (map_difference(), v2 as the baseline) in
# the title.
as_raster <- function(values, name) {
  r <- terra::rast(lattice)
  v <- rep(NA_real_, terra::ncell(r))
  v[grid$cells$cell] <- values
  terra::values(r) <- v
  names(r) <- name
  r
}

for (sp in names(parity_maps)) {
  one <- parity_maps[[sp]]
  panels <- Filter(Negate(is.null), list(
    `exp_000 (median draw)` = one$exp_000,
    `v2 published coefficients` = one$v2
  ))

  breaks <- unique(stats::quantile(
    unlist(panels), seq(0, 1, 0.1), na.rm = TRUE, names = FALSE
  ))
  colours <- grDevices::hcl.colors(length(breaks) - 1, "viridis")

  subtitle <- if (is.null(one$v2)) {
    "no published v2 coefficients"
  } else {
    stats_row <- map_difference(one$v2, one$exp_000)[1, ]
    sprintf("MD %.3g, MAD %.3g, r %.3f, slope %.3f",
            stats_row$md, stats_row$mad, stats_row$correlation,
            stats_row$slope)
  }

  grDevices::png(file.path(png_dir, paste0(safe_name(sp), ".png")),
                 width = 600 * length(panels), height = 1000,
                 res = 110)
  graphics::par(mfrow = c(1, length(panels)), oma = c(0, 0, 3, 0))

  # The full grid extent keeps panels aligned when a species is
  # mapped in one region only; the legend sits in the empty
  # south-west corner (BC), so both panels have the same layout
  for (k in names(panels)) {
    terra::plot(as_raster(panels[[k]], k), breaks = breaks,
                col = colours, main = k, axes = FALSE,
                ext = terra::ext(lattice),
                plg = list(title = "decile", x = "bottomleft",
                           cex = 0.8, bty = "n"))
  }

  graphics::mtext(paste0(one$taxon, ": ", sp, "  |  ", subtitle),
                  outer = TRUE, line = 1)
  grDevices::dev.off()
}

cat("PNGs in", normalizePath(png_dir), "\n")

# End of script ----
