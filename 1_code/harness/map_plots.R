# ---
# title: Figures for Comparing an Experiment's Maps with a Baseline's
# author: Brendan Casey
# created: 2026-12-10
# inputs:
#   - both experiments' saved maps,
#     2_pipeline/<id>/predictions/<run>/<species>__<scenario>.rds
#     (read with read_map_prediction(), map_compare.R)
#   - 3_output/<id>/tables/map_comparison.csv and
#     map_comparison_zonal.csv (compare_map_predictions())
# outputs:
#   - ggplot objects, and from write_map_comparison_figures(), in
#     3_output/<id>/figures/map_compare/ (gitignored, like maps/):
#     - <species>__histogram.png, the distribution of D (#14)
#     - <species>__difference_map.png, D mapped (#17), and with
#       `write_tif` the difference GeoTIFF
#     - <species>__scatter.png, experiment vs baseline (#24)
#     - components.png, MAD's components by experiment (#26)
#     - zonal_<zone_var>.png, MD contributions by zone (#27)
# notes:
#   - D = experiment - baseline, so red (positive) is where the
#     experiment predicts more, blue where it predicts less, as
#     map_difference() reads it.
#   - Colours (blue / red diverging pair with a grey midpoint, a
#     single blue ramp for counts, the first three categorical
#     slots for the components) are the reference palette of the
#     data-visualization guide; the three components pass its
#     colour-vision checks for every pair. Orange and aqua are
#     below 3:1 contrast on white, so the component chart keeps
#     its legend, and the CSV tables are the table view.
#   - The scatter uses hexagons when the hexbin package is
#     installed, square bins otherwise (664,762 points would
#     overplot as dots).
#   - ggplot2 is called with its prefix, not attached, so loading
#     the harness does not mask anything. terra and sciSpatialR
#     are needed only for the difference map.
# ---

# 1. Setup ----

## 1.1 Load packages ----
library(data.table) # tables (version: 1.18.0)
# ggplot2 (version: 4.0.3) and scales (1.4.0) are called with
# their prefixes; terra and sciSpatialR only for difference maps.

# 2. Shared look ----

## 2.1 map_plot_colours() ----

#' The Colours Every Map-Comparison Figure Uses
#'
#' @return A named list of hex colours.
#'
#' @example # Example usage of the function
#' # map_plot_colours()$positive
map_plot_colours <- function() {
  list(
    negative = "#257de0", # experiment lower
    positive = "#ec4647", # experiment higher
    midpoint = "#efefef", # no difference
    negligible = "#c2c2c2", # |D| below the grey-out threshold
    single = "#257de0", # one-series marks
    ramp_low = "#cce3fd",
    ramp_high = "#0e3d7e",
    ink = "#191919",
    ink_secondary = "#666666",
    grid = "#e7e7e7",
    axis = "#c2c2c2",
    components = c(
      quantity = "#257de0",
      allocation_across = "#f47230",
      allocation_within = "#00b894"
    )
  )
}

## 2.2 theme_map_compare() ----

#' A Quiet Theme for the Map-Comparison Figures
#'
#' Hairline grid, grey axis text, no minor grid.
#'
#' @param base_size Numeric. Base font size, points.
#' @return A ggplot2 theme.
#'
#' @example # Example usage of the function
#' # ggplot2::ggplot() + theme_map_compare()
theme_map_compare <- function(base_size = 10) {
  colours <- map_plot_colours()

  ggplot2::theme_minimal(base_size = base_size) +
    ggplot2::theme(
      panel.grid.major = ggplot2::element_line(
        colour = colours$grid, linewidth = 0.3
      ),
      panel.grid.minor = ggplot2::element_blank(),
      axis.text = ggplot2::element_text(
        colour = colours$ink_secondary
      ),
      axis.title = ggplot2::element_text(
        colour = colours$ink_secondary
      ),
      plot.title = ggplot2::element_text(colour = colours$ink),
      plot.subtitle = ggplot2::element_text(
        colour = colours$ink_secondary
      ),
      plot.caption = ggplot2::element_text(
        colour = colours$ink_secondary, hjust = 0
      ),
      strip.text = ggplot2::element_text(colour = colours$ink),
      legend.title = ggplot2::element_text(
        colour = colours$ink_secondary
      ),
      legend.text = ggplot2::element_text(
        colour = colours$ink_secondary
      ),
      plot.background = ggplot2::element_rect(
        fill = "white", colour = NA
      )
    )
}

## 2.3 check_plot_packages() ----

#' Stop Early When a Figure's Packages Are Missing
#'
#' @param packages Character. Package names.
#' @return NULL, invisibly; an error naming what is missing.
#'
#' @example # Example usage of the function
#' # check_plot_packages(c("ggplot2", "terra"))
check_plot_packages <- function(packages = "ggplot2") {
  missing <- packages[!vapply(packages, requireNamespace,
                              logical(1), quietly = TRUE)]

  if (length(missing) > 0) {
    stop("These figures need: ", paste(missing, collapse = ", "),
         call. = FALSE)
  }

  invisible(NULL)
}

# 3. Data for the figures ----

## 3.1 map_comparison_cells() ----

#' Both Maps of One Species, Cell by Cell
#'
#' Reads the two saved maps, checks they were made alike
#' (check_map_alignment()), and lines them up on LinkID.
#'
#' @param candidate_dir,baseline_dir Character. The two
#'   experiments' pipeline folders.
#' @param run,species Character. The prediction job.
#' @param scenario,stat Character. As read_map_prediction().
#' @param cells A data.frame of grid cells with `LinkID` and `wN`;
#'   other columns (e.g. NrName) ride along.
#' @return A data.table, one row per candidate cell: `LinkID`,
#'   `cell`, `x` (baseline), `y` (candidate), `d` (y - x),
#'   `wn_band`, and the other `cells` columns.
#'
#' @example # Example usage of the function
#' # map_comparison_cells("2_pipeline/exp_001_xgboost",
#' #                      "2_pipeline/exp_000_parity_v2",
#' #                      "bird", "AMRO", cells = grid$cells)
map_comparison_cells <- function(candidate_dir, baseline_dir, run,
                                 species, scenario = "current",
                                 stat = "median_draw", cells) {
  candidate <- read_map_prediction(candidate_dir, run, species,
                                   scenario, stat)
  baseline <- read_map_prediction(baseline_dir, run, species,
                                  scenario, stat)
  check <- check_map_alignment(candidate, baseline)

  if (length(check$problems) > 0) {
    stop(species, ": the maps cannot be compared: ",
         paste(check$problems, collapse = "; "), call. = FALSE)
  }

  at <- match(candidate$LinkID, cells$LinkID)

  if (anyNA(at)) {
    stop(species, ": ", sum(is.na(at)), " cells are not on the ",
         "grid.", call. = FALSE)
  }

  x <- baseline$values[match(candidate$LinkID, baseline$LinkID)]
  y <- candidate$values
  out <- data.table(
    LinkID = candidate$LinkID, cell = candidate$cell,
    x = x, y = y, d = y - x
  )
  extra <- setdiff(names(cells), names(out))
  out <- cbind(out, as.data.table(cells)[at, extra, with = FALSE])
  out[, wn_band := wn_band(out$wN)]
  out
}

## 3.2 collect_map_comparisons() ----

#' Every Experiment's Map Comparison, in One Table
#'
#' @param output_root Character. The folder holding each
#'   experiment's output folder (3_output).
#' @param file Character. "map_comparison.csv" or
#'   "map_comparison_zonal.csv".
#' @return A data.table with an `experiment` column (the output
#'   folder's name); empty when no experiment has the table.
#'
#' @example # Example usage of the function
#' # collect_map_comparisons("3_output")
collect_map_comparisons <- function(output_root = "3_output",
                                    file = "map_comparison.csv") {
  paths <- Sys.glob(file.path(output_root, "*", "tables", file))

  if (length(paths) == 0) {
    return(data.table())
  }

  rbindlist(lapply(paths, function(path) {
    rows <- fread(path, na.strings = "")
    rows[, experiment := basename(dirname(dirname(path)))]
    setcolorder(rows, "experiment")
    rows
  }), fill = TRUE)
}

# 4. Figures ----

## 4.1 plot_difference_histogram() ----

#' The Distribution of Cell Differences (#14)
#'
#' A histogram of D on an x-axis symmetric about 0, with lines at
#' 0 and at MD. A pseudo-log axis spreads a narrow spike of near-
#' zero differences while keeping the sign.
#'
#' @param d Numeric. Cell differences, experiment - baseline.
#' @param md Numeric or NULL. The mean difference to mark; NULL
#'   takes mean(d).
#' @param bins Integer. Histogram bins.
#' @param pseudo_log Logical. Use a pseudo-log x-axis.
#' @param sigma Numeric or NULL. The pseudo-log's linear range
#'   around 0; NULL takes the 25th percentile of |D| above 0.
#' @param title,subtitle Character or NULL.
#' @return A ggplot.
#'
#' @example # Example usage of the function
#' # plot_difference_histogram(cells$d, title = "AMRO")
plot_difference_histogram <- function(d, md = NULL, bins = 80L,
                                      pseudo_log = FALSE,
                                      sigma = NULL, title = NULL,
                                      subtitle = NULL) {
  check_plot_packages("ggplot2")
  colours <- map_plot_colours()
  d <- d[!is.na(d)]

  if (length(d) == 0) {
    stop("No differences to plot.", call. = FALSE)
  }

  md <- md %||% mean(d)
  reach <- max(abs(d))
  reach <- if (reach > 0) reach else 1

  transform <- if (pseudo_log) {
    nonzero <- abs(d[d != 0])
    sigma <- sigma %||% if (length(nonzero) > 0) {
      stats::quantile(nonzero, 0.25, names = FALSE)
    } else {
      1
    }
    scales::pseudo_log_trans(sigma = sigma)
  } else {
    "identity"
  }

  ggplot2::ggplot(data.frame(d = d), ggplot2::aes(x = d)) +
    ggplot2::geom_histogram(
      bins = bins, fill = colours$single, colour = "white",
      linewidth = 0.2
    ) +
    ggplot2::geom_vline(xintercept = 0, colour = colours$axis,
                        linewidth = 0.6) +
    ggplot2::geom_vline(xintercept = md, colour = colours$ink,
                        linetype = "dashed", linewidth = 0.5) +
    # The label sits on the side of MD away from 0, clear of the
    # zero line
    ggplot2::annotate(
      "text", x = md, y = Inf, vjust = 1.5,
      hjust = if (md < 0) 1.1 else -0.1,
      label = paste("MD", signif(md, 3)), colour = colours$ink,
      size = 3
    ) +
    ggplot2::scale_x_continuous(
      limits = c(-reach, reach), oob = scales::oob_keep,
      transform = transform
    ) +
    ggplot2::scale_y_continuous(labels = scales::label_comma()) +
    ggplot2::labs(
      x = "D, experiment - baseline", y = "Cells",
      title = title,
      subtitle = subtitle %||% if (pseudo_log) {
        "Pseudo-log x-axis"
      }
    ) +
    theme_map_compare()
}

## 4.2 plot_difference_map() ----

#' The Difference Mapped (#17)
#'
#' D on the prediction grid with a diverging palette centred on
#' 0. Cells with |D| under `negligible` are drawn grey, so only
#' differences worth reading carry colour. Pass `limits` to give
#' every experiment's map of a species the same scale. A species
#' mapped in one region leaves gaps between columns, and ggplot2
#' then warns the raster is uneven when drawn; cells sit on whole
#' lattice columns, so the shift it warns of is nil.
#'
#' @param d Numeric. Cell differences, experiment - baseline.
#' @param cell Integer. Each value's cell on `lattice`.
#' @param limits Numeric (2) or NULL. The colour range; values
#'   beyond it take the end colours. NULL is symmetric at the
#'   99.5th percentile of |D|.
#' @param negligible Numeric or NULL. Grey below this |D|.
#' @param lattice A terra SpatRaster, or NULL for
#'   sciSpatialR::ab_grid().
#' @param tif Character or NULL. Also write D as a GeoTIFF here.
#' @param title,subtitle Character or NULL.
#' @return A ggplot.
#'
#' @example # Example usage of the function
#' # plot_difference_map(cells$d, cells$cell,
#' #                     negligible = 0.01 * mean(cells$x))
plot_difference_map <- function(d, cell, limits = NULL,
                                 negligible = NULL, lattice = NULL,
                                 tif = NULL, title = NULL,
                                 subtitle = NULL) {
  check_plot_packages(c("ggplot2", "terra"))
  colours <- map_plot_colours()

  if (length(d) != length(cell)) {
    stop("`d` and `cell` differ in length.", call. = FALSE)
  }

  if (is.null(lattice)) {
    check_plot_packages("sciSpatialR")
    lattice <- sciSpatialR::ab_grid()
  }

  # Step 1: Each cell's place on the lattice, as the GeoTIFFs
  # place them (write_species_prediction()). Whole-number column
  # and row, not metres: projected centres carry rounding that
  # makes ggplot2 read the raster as uneven. The map has no axes,
  # so nothing is lost.
  rc <- terra::rowColFromCell(lattice, cell)
  cells <- data.table(x = rc[, 2], y = -rc[, 1], d = d)[!is.na(d)]

  if (nrow(cells) == 0) {
    stop("No differences to map.", call. = FALSE)
  }

  if (!is.null(tif)) {
    r <- terra::rast(lattice)
    values <- rep(NA_real_, terra::ncell(r))
    values[cell] <- d
    terra::values(r) <- values
    names(r) <- "difference"
    dir.create(dirname(tif), recursive = TRUE, showWarnings = FALSE)
    terra::writeRaster(
      r, tif, datatype = "FLT4S", overwrite = TRUE,
      gdal = c("COMPRESS=DEFLATE", "TILED=YES")
    )
  }

  # Step 2: A symmetric colour range, so 0 is the grey midpoint
  if (is.null(limits)) {
    reach <- stats::quantile(abs(cells$d), 0.995, names = FALSE)
    reach <- if (reach > 0) reach else max(abs(cells$d), 1e-12)
    limits <- c(-reach, reach)
  }

  # Step 3: One layer; negligible cells carry no value and take
  # the scale's grey `na.value`. (Two layers would each have gaps
  # between columns, which ggplot2 warns about.)
  if (!is.null(negligible)) {
    cells[abs(d) < negligible, d := NA_real_]
  }

  # The whole lattice's extent, so a species mapped in one region
  # lines up with every other species' map
  p <- ggplot2::ggplot(cells, ggplot2::aes(x = x, y = y, fill = d)) +
    ggplot2::geom_raster() +
    ggplot2::coord_equal(
      xlim = c(0.5, terra::ncol(lattice) + 0.5),
      ylim = c(-terra::nrow(lattice) - 0.5, -0.5),
      expand = FALSE
    ) +
    ggplot2::theme_void(base_size = 10) +
    ggplot2::theme(
      plot.margin = ggplot2::margin(8, 8, 8, 8),
      plot.title = ggplot2::element_text(colour = colours$ink),
      plot.subtitle = ggplot2::element_text(
        colour = colours$ink_secondary
      ),
      plot.caption = ggplot2::element_text(
        colour = colours$ink_secondary, hjust = 0
      ),
      legend.title = ggplot2::element_text(
        colour = colours$ink_secondary
      ),
      legend.text = ggplot2::element_text(
        colour = colours$ink_secondary
      ),
      plot.background = ggplot2::element_rect(
        fill = "white", colour = NA
      )
    )

  p +
    ggplot2::scale_fill_gradient2(
      low = colours$negative, mid = colours$midpoint,
      high = colours$positive, midpoint = 0, limits = limits,
      oob = scales::oob_squish, na.value = colours$negligible,
      name = "D"
    ) +
    ggplot2::labs(
      title = title, subtitle = subtitle,
      caption = paste0(
        "Red: experiment higher. Blue: lower.",
        if (!is.null(negligible)) {
          paste0(" Grey: |D| < ", signif(negligible, 2), ".")
        },
        " White: not mapped."
      )
    )
}

## 4.3 plot_map_scatter() ----

#' Experiment Against Baseline, Cell by Cell (#24)
#'
#' Binned counts (hexagons with hexbin installed, squares
#' otherwise), on square panels with the same range on both axes,
#' the 1:1 line (dashed) and the least-squares line of the
#' experiment on the baseline (solid), one panel per band. Each
#' panel is labelled with its MD, MAD, r and slope
#' (map_difference()).
#'
#' @param x,y Numeric. Baseline and experiment values.
#' @param band Character or NULL. A panel per value (e.g. the
#'   wn_band()); NULL is one panel.
#' @param bins Integer. Bins across each axis.
#' @param title,subtitle Character or NULL.
#' @return A ggplot.
#'
#' @example # Example usage of the function
#' # plot_map_scatter(cells$x, cells$y, cells$wn_band)
plot_map_scatter <- function(x, y, band = NULL, bins = 60L,
                             title = NULL, subtitle = NULL) {
  check_plot_packages("ggplot2")
  colours <- map_plot_colours()

  if (length(x) != length(y) ||
        (!is.null(band) && length(band) != length(x))) {
    stop("`x`, `y` and `band` differ in length.", call. = FALSE)
  }

  points <- data.table(x = x, y = y,
                       band = if (is.null(band)) "all" else band)
  points <- points[!is.na(x) & !is.na(y) & !is.na(band)]

  if (nrow(points) == 0) {
    stop("No cells with both values.", call. = FALSE)
  }

  # North to south, as the province reads
  order <- c("north", "blend", "south")
  levels <- c(intersect(order, unique(points$band)),
              sort(setdiff(unique(points$band), order)))
  points[, band := factor(band, levels = levels)]

  # Step 1: Each panel's numbers and fitted line
  fits <- points[, {
    m <- suppressWarnings(map_difference(x, y))[1, ]
    list(
      slope = m$slope,
      intercept = m$mean_y - m$slope * m$mean_x,
      label = sprintf("MD %s\nMAD %s\nr %.3f\nslope %.2f",
                      signif(m$md, 3), signif(m$mad, 3),
                      m$correlation, m$slope)
    )
  }, by = band]

  range_xy <- range(c(points$x, points$y))
  bin_layer <- if (requireNamespace("hexbin", quietly = TRUE)) {
    ggplot2::geom_hex(bins = bins)
  } else {
    ggplot2::geom_bin_2d(bins = bins)
  }

  ggplot2::ggplot(points, ggplot2::aes(x = x, y = y)) +
    bin_layer +
    ggplot2::geom_abline(slope = 1, intercept = 0,
                         colour = colours$ink_secondary,
                         linetype = "dashed", linewidth = 0.5) +
    ggplot2::geom_abline(
      data = fits[!is.na(slope)],
      ggplot2::aes(slope = slope, intercept = intercept),
      colour = colours$ink, linewidth = 0.6
    ) +
    # Placed in data units with hjust 0, so every line of the
    # label starts at the same left edge
    ggplot2::geom_text(
      data = fits, ggplot2::aes(label = label),
      x = range_xy[1] + 0.03 * diff(range_xy),
      y = range_xy[2] - 0.03 * diff(range_xy),
      hjust = 0, vjust = 1, size = 2.8, colour = colours$ink,
      lineheight = 0.95
    ) +
    ggplot2::scale_fill_gradient(
      low = colours$ramp_low, high = colours$ramp_high,
      transform = "log10", name = "Cells",
      labels = scales::label_comma()
    ) +
    ggplot2::facet_wrap(~band, nrow = 1) +
    ggplot2::coord_equal(xlim = range_xy, ylim = range_xy) +
    ggplot2::labs(
      x = "Baseline", y = "Experiment", title = title,
      subtitle = subtitle,
      caption = paste("Dashed: 1:1. Solid: least-squares fit of",
                      "the experiment on the baseline.")
    ) +
    theme_map_compare()
}

## 4.4 plot_map_components() ----

#' MAD's Components, One Bar per Experiment (#26)
#'
#' Stacked quantity, allocation across strata and allocation
#' within strata; the bar's height is the MAD. One panel per
#' species, each on its own scale (species differ in units).
#'
#' @param comparisons A collect_map_comparisons() table.
#' @param stratification Character. Which strata split
#'   allocation: "wn_band", "NrName", or "none" (no across).
#' @param species Character or NULL. Species to show; NULL for
#'   all.
#' @param title Character or NULL.
#' @return A ggplot.
#'
#' @example # Example usage of the function
#' # plot_map_components(collect_map_comparisons("3_output"))
plot_map_components <- function(comparisons,
                                stratification = "wn_band",
                                species = NULL, title = NULL) {
  check_plot_packages("ggplot2")
  colours <- map_plot_colours()
  parts <- names(colours$components)
  needed <- c("experiment", "species", "status", "scale",
              "stratification", parts)
  absent <- setdiff(needed, names(comparisons))

  if (length(absent) > 0) {
    stop("`comparisons` lacks ", paste(absent, collapse = ", "),
         "; read it with collect_map_comparisons().", call. = FALSE)
  }

  keep <- comparisons$status == "ok" &
    comparisons$scale == "response" &
    comparisons$stratification == stratification

  if (!is.null(species)) {
    keep <- keep & comparisons$species %in% species
  }

  rows <- as.data.table(comparisons)[keep]

  if (nrow(rows) == 0) {
    stop("No compared rows for stratification `", stratification,
         "`.", call. = FALSE)
  }

  long <- melt(rows, id.vars = c("experiment", "species"),
               measure.vars = parts, variable.name = "component",
               variable.factor = FALSE)
  long[, component := factor(component, levels = rev(parts))]

  labels <- c(
    quantity = "Quantity",
    allocation_across = "Allocation across strata",
    allocation_within = "Allocation within strata"
  )

  ggplot2::ggplot(
    long,
    ggplot2::aes(x = experiment, y = value, fill = component)
  ) +
    ggplot2::geom_col(width = 0.6, colour = "white",
                      linewidth = 0.4) +
    ggplot2::facet_wrap(~species, scales = "free_y") +
    # Three significant figures: maps that agree to rounding
    # (1e-15) otherwise get eight-digit axis labels
    ggplot2::scale_y_continuous(labels = function(b) signif(b, 3)) +
    ggplot2::scale_fill_manual(
      values = colours$components, labels = labels,
      breaks = parts, name = NULL
    ) +
    ggplot2::labs(
      x = NULL, y = "MAD and its components (map units)",
      title = title,
      subtitle = paste0("Strata: ", stratification)
    ) +
    theme_map_compare() +
    ggplot2::theme(
      legend.position = "bottom",
      panel.grid.major.x = ggplot2::element_blank(),
      axis.text.x = ggplot2::element_text(angle = 30, hjust = 1)
    )
}

## 4.5 plot_zonal_contributions() ----

#' Each Zone's Contribution to the Provincial MD or MAD (#27)
#'
#' Horizontal bars, red where the zone pushes the province's MD
#' up, blue where down. Contributions over a zone variable sum to
#' the provincial value, so the bars show where it comes from.
#'
#' @param zonal A map_comparison_zonal.csv table.
#' @param zone_var Character. e.g. "NrName".
#' @param measure Character. "md_contribution" or
#'   "mad_contribution".
#' @param species Character or NULL. Species to show.
#' @param title Character or NULL.
#' @return A ggplot.
#'
#' @example # Example usage of the function
#' # plot_zonal_contributions(zonal, "NrName")
plot_zonal_contributions <- function(zonal, zone_var = "NrName",
                                     measure = "md_contribution",
                                     species = NULL, title = NULL) {
  check_plot_packages("ggplot2")
  colours <- map_plot_colours()

  if (!measure %in% c("md_contribution", "mad_contribution")) {
    stop("`measure` must be \"md_contribution\" or ",
         "\"mad_contribution\".", call. = FALSE)
  }

  # Filters built outside [ ], where these names would be columns
  keep <- zonal$zone_var == zone_var

  if (!is.null(species)) {
    keep <- keep & zonal$species %in% species
  }

  rows <- as.data.table(zonal)[keep]

  if (nrow(rows) == 0) {
    stop("No zonal rows for `", zone_var, "`.", call. = FALSE)
  }

  rows[, value := get(measure)]
  rows[, zone := ifelse(is.na(zone), "(no zone)",
                        as.character(zone))]
  # Zones in the same order in every panel: largest first
  ranking <- rows[, list(size = sum(abs(value))), by = zone]
  rows[, zone := factor(zone,
                        levels = ranking$zone[order(ranking$size)])]
  rows[, direction := ifelse(value >= 0, "up", "down")]

  ggplot2::ggplot(
    rows, ggplot2::aes(x = value, y = zone, fill = direction)
  ) +
    ggplot2::geom_col(width = 0.7) +
    ggplot2::geom_vline(xintercept = 0, colour = colours$axis,
                        linewidth = 0.5) +
    ggplot2::scale_fill_manual(
      values = c(up = colours$positive, down = colours$negative),
      guide = "none"
    ) +
    ggplot2::facet_wrap(~species, scales = "free_x") +
    ggplot2::scale_x_continuous(labels = function(b) signif(b, 3)) +
    ggplot2::labs(
      x = if (measure == "md_contribution") {
        "Contribution to the provincial MD"
      } else {
        "Contribution to the provincial MAD"
      },
      y = NULL, title = title, subtitle = zone_var
    ) +
    theme_map_compare() +
    ggplot2::theme(panel.grid.major.y = ggplot2::element_blank())
}

# 5. write_map_comparison_figures() ----

#' Write the Map-Comparison Figures for an Experiment
#'
#' For each species: the histogram, the difference map and the
#' scatter; then one component chart across every experiment
#' that has a map_comparison.csv, and the zonal chart. Run
#' compare_map_predictions() first.
#'
#' @param candidate_config An experiment_config() with maps.
#' @param species Character or NULL. Species to draw (mapped
#'   names, e.g. "Moose"); NULL for every species compared.
#' @param baseline Character. The baseline's id.
#' @param scenario,stat Character. The maps compared.
#' @param zone_var Character. The zones for the zonal chart.
#' @param stratification Character. The strata for the component
#'   chart.
#' @param limits A named list by species of colour ranges for the
#'   difference map, or NULL for each map's own range. Give the
#'   same ranges to every experiment to compare their maps.
#' @param negligible_share Numeric. Grey cells with |D| below
#'   this share of the baseline's mean (0.01 is 1%).
#' @param write_tif Logical. Also write each difference GeoTIFF.
#' @param baseline_pipeline_dir Character or NULL. The baseline's
#'   pipeline folder; NULL for baseline_dirs()'s (the share copy
#'   for exp_000).
#' @param baseline_label Character or NULL. The baseline's name in
#'   subtitles; NULL for `baseline`.
#' @param figure_dir Character or NULL. Where figures go; NULL for
#'   the candidate's figures/map_compare/.
#' @param comparison,zonal Tables from compare_map_set() or NULL.
#'   Given, the component and zonal charts are drawn from them;
#'   NULL draws every experiment's map_comparison.csv
#'   (collect_map_comparisons()) and the candidate's
#'   map_comparison_zonal.csv. Pass them for a comparison written
#'   under other names (e.g. exp_000 against v2).
#' @return The paths written, invisibly.
#'
#' @example # Example usage of the function
#' # write_map_comparison_figures(
#' #   config, c("AMRO", "Vicia.americana")
#' # )
write_map_comparison_figures <- function(
  candidate_config,
  species = NULL,
  baseline = candidate_config$baseline,
  scenario = "current",
  stat = "median_draw",
  zone_var = "NrName",
  stratification = "wn_band",
  limits = NULL,
  negligible_share = 0.01,
  write_tif = FALSE,
  baseline_pipeline_dir = NULL,
  baseline_label = NULL,
  figure_dir = NULL,
  comparison = NULL,
  zonal = NULL
) {
  check_plot_packages(c("ggplot2", "terra", "sciSpatialR"))
  root <- candidate_config$project_root

  if (is.null(baseline) && is.null(baseline_pipeline_dir)) {
    stop("No baseline: give `baseline` or its pipeline folder.",
         call. = FALSE)
  }

  baseline_pipeline_dir <- baseline_pipeline_dir %||%
    experiment_baseline_dirs(candidate_config, baseline)$pipeline_dir
  baseline_label <- baseline_label %||% baseline %||%
    basename(baseline_pipeline_dir)
  candidate_label <- basename(candidate_config$out_dir)
  fig_dir <- figure_dir %||%
    file.path(candidate_config$out_dir, "figures", "map_compare")
  dir.create(fig_dir, recursive = TRUE, showWarnings = FALSE)

  grid <- load_spatial_grid(candidate_config$prediction$grid_dir)
  cells <- grid$cells[, c("LinkID", "wN", "NrName"), drop = FALSE]
  lattice <- sciSpatialR::ab_grid()

  jobs <- Filter(function(job) {
    is.null(species) || job$species %in% species
  }, spatial_jobs(candidate_config))

  written <- character(0)
  save <- function(plot, name, width, height) {
    path <- file.path(fig_dir, name)
    # A species mapped in one region leaves gaps between lattice
    # columns, which ggplot2 calls uneven; on whole-number columns
    # its shift is nil, so that one warning is muffled
    withCallingHandlers(
      ggplot2::ggsave(path, plot, width = width, height = height,
                      dpi = 150, bg = "white"),
      warning = function(cond) {
        if (grepl("uneven", conditionMessage(cond))) {
          invokeRestart("muffleWarning")
        }
      }
    )
    written <<- c(written, path)
  }

  # Step 1: Per species
  for (job in jobs) {
    one <- tryCatch(
      map_comparison_cells(candidate_config$pipeline_dir,
                           baseline_pipeline_dir, job$label,
                           job$species, scenario, stat, cells),
      error = function(e) {
        message("No figures for ", job$species, ": ",
                conditionMessage(e))
        NULL
      }
    )

    if (is.null(one)) {
      next
    }

    stem <- safe_name(job$species)
    heading <- paste0(job$taxon, ": ", job$species)
    versus <- paste0(candidate_label, " vs ", baseline_label,
                     " (", stat, ", ", scenario, ")")

    save(plot_difference_histogram(one$d, title = heading,
                                   subtitle = versus),
         paste0(stem, "__histogram.png"), 7, 4.5)

    save(plot_difference_map(
      one$d, one$cell, limits = limits[[job$species]],
      negligible = negligible_share * mean(one$x, na.rm = TRUE),
      lattice = lattice,
      tif = if (write_tif) {
        file.path(fig_dir, paste0(stem, "__difference.tif"))
      },
      title = heading, subtitle = versus
    ), paste0(stem, "__difference_map.png"), 6, 8.5)

    save(plot_map_scatter(one$x, one$y, one$wn_band,
                          title = heading, subtitle = versus),
         paste0(stem, "__scatter.png"), 11, 4.8)
  }

  # Step 2: Across experiments, and by zone. A comparison passed
  # in is one experiment's: its bar is named for the candidate.
  compared <- if (is.null(comparison)) {
    collect_map_comparisons(file.path(root, "3_output"))
  } else {
    one <- copy(as.data.table(comparison))
    if (!"experiment" %in% names(one)) {
      one[, experiment := candidate_label]
    }
    one
  }
  drawn <- vapply(jobs, `[[`, character(1), "species")

  if (nrow(compared) > 0 && any(compared$species %in% drawn)) {
    n_species <- length(intersect(drawn, compared$species))
    save(
      plot_map_components(compared, stratification,
                          species = drawn,
                          title = "Where each map's MAD comes from"),
      "components.png", 10, 3 + 2.2 * ceiling(n_species / 4)
    )
  }

  zonal_path <- file.path(candidate_config$out_dir, "tables",
                          "map_comparison_zonal.csv")

  if (is.null(zonal) && file.exists(zonal_path)) {
    zonal <- fread(zonal_path, na.strings = "")
  }

  if (!is.null(zonal) && nrow(zonal) > 0) {
    zonal <- as.data.table(zonal)
    zonal <- zonal[zonal$species %in% drawn &
                     zonal$zone_var == zone_var]

    if (nrow(zonal) > 0) {
      n_species <- length(unique(zonal$species))
      save(
        plot_zonal_contributions(zonal, zone_var,
                                 title = "Where the MD comes from"),
        paste0("zonal_", zone_var, ".png"), 10,
        2.5 + 2.2 * ceiling(n_species / 3)
      )
    }
  }

  cat("Wrote ", length(written), " figures to ", fig_dir, "\n",
      sep = "")
  invisible(written)
}

# End of script ----
