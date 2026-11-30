# ---
# title: Compare Two Prediction Maps, Cell by Cell
# author: Brendan Casey
# created: 2026-11-20
# inputs:
#   - two numeric maps over the same cells: `x`, the baseline
#     (reference), and `y`, the experiment
#   - optionally a stratum per cell, zone columns and cell weights
# outputs:
#   - map_difference(): the overall difference metrics, one row
#     per scale
#   - map_difference_zonal(): the difference by zone, one row per
#     zone variable and zone
# notes:
#   - Metrics follow Pontius (2022), Metrics That Make a
#     Difference, ch. 8-9 (doi:10.1007/978-3-030-70765-1). With
#     D = y - x: the mean deviation (MD), the mean absolute
#     deviation (MAD), MAD split into quantity (|MD|) and
#     allocation, and allocation split into across and within
#     strata. quantity + allocation_across + allocation_within ==
#     mad.
#   - Pearson r and the slope of y on x use one denominator for
#     variance and covariance, so slope = cov / var exactly.
#   - Unweighted by default, as Pontius assumes equal-area cells;
#     `weights` (e.g. AreaKm2) weights every sum and moment.
#   - The grid is a census, so no p-values or significance. RMSE,
#     R-squared, Nash-Sutcliffe E, Willmott's d and kappa are left
#     out on purpose.
#   - The name compare_maps() is taken by exp_000's
#     04_compare_predictions.R, which runs where harness functions
#     are visible; do not reuse it here.
#   - Planned (not yet here): the RDS reader, alignment checks and
#     the experiment-vs-baseline driver.
# ---

# 1. Setup ----

## 1.1 Load packages ----
library(data.table) # grouped sums and long tables (version: 1.18.0)

# 2. Helpers ----

## 2.1 paired_cells() ----

#' Check Two Maps and Find the Cells Both Cover
#'
#' @param x,y Numeric, one value per cell.
#' @param weights Numeric or NULL. Cell weights, finite and not
#'   negative.
#' @param ... Further per-cell vectors (strata, zone tables) whose
#'   length (or rows) must match `x`. NULL entries are skipped.
#' @return A list: `keep` (logical, both non-NA), `na_mismatch`
#'   (cells non-NA on one side only), and `w` (weights, 1 when
#'   `weights` is NULL).
#'
#' @example # Example usage of the function
#' # paired_cells(c(1, NA, 3), c(1, 2, NA))
paired_cells <- function(x, y, weights = NULL, ...) {
  if (!is.numeric(x) || !is.numeric(y)) {
    stop("`x` and `y` must be numeric.", call. = FALSE)
  }

  if (length(x) != length(y)) {
    stop("`x` and `y` differ in length (", length(x), " and ",
         length(y), ").", call. = FALSE)
  }

  others <- Filter(Negate(is.null), list(weights = weights, ...))

  for (name in names(others)) {
    one <- others[[name]]
    size <- if (is.data.frame(one)) nrow(one) else length(one)

    if (size != length(x)) {
      stop("`", name, "` has ", size, " values; `x` has ",
           length(x), ".", call. = FALSE)
    }
  }

  if (!is.null(weights) &&
        (!is.numeric(weights) || any(!is.finite(weights)) ||
           any(weights < 0))) {
    stop("`weights` must be finite and not negative.",
         call. = FALSE)
  }

  keep <- !is.na(x) & !is.na(y)

  if (!any(keep)) {
    stop("No cell has a value in both maps, so there is nothing ",
         "to compare.", call. = FALSE)
  }

  w <- if (is.null(weights)) rep(1, length(x)) else weights

  if (sum(w[keep]) <= 0) {
    stop("The weights of the compared cells sum to zero.",
         call. = FALSE)
  }

  list(
    keep = keep,
    na_mismatch = sum(is.na(x) != is.na(y)),
    w = w
  )
}

## 2.2 weighted_moments() ----

#' Weighted Means, Variances and Covariance with One Denominator
#'
#' Dividing variance and covariance by the same total weight
#' makes slope = cov / var exact, as Pontius defines it.
#'
#' @param x,y Numeric, complete.
#' @param w Numeric weights, same length.
#' @return A list: `mean_x`, `mean_y`, `correlation`, `slope`, and
#'   `constant_x`, `constant_y` (logical).
#'
#' @example # Example usage of the function
#' # weighted_moments(c(8, 9, 11, 12), c(4, 5, 15, 16), rep(1, 4))
weighted_moments <- function(x, y, w) {
  total <- sum(w)
  mean_x <- sum(w * x) / total
  mean_y <- sum(w * y) / total

  # Exact constancy, not a variance threshold: a mean of equal
  # values can carry rounding, so the variance need not be 0
  constant_x <- diff(range(x)) == 0
  constant_y <- diff(range(y)) == 0

  var_x <- sum(w * (x - mean_x)^2) / total
  var_y <- sum(w * (y - mean_y)^2) / total
  cov_xy <- sum(w * (x - mean_x) * (y - mean_y)) / total

  list(
    mean_x = mean_x,
    mean_y = mean_y,
    correlation = if (constant_x || constant_y) {
      NA_real_
    } else {
      cov_xy / sqrt(var_x * var_y)
    },
    slope = if (constant_x) NA_real_ else cov_xy / var_x,
    constant_x = constant_x,
    constant_y = constant_y
  )
}

## 2.3 log_eps() ----

#' The Offset That Puts Two Maps on a Log Scale
#'
#' Half the smallest positive value across both maps, so x and y
#' share one transform. NA when there is no positive value or any
#' value is negative (the log scale is for non-negative maps).
#'
#' @param x,y Numeric, complete.
#' @return Numeric, one value.
#'
#' @example # Example usage of the function
#' # log_eps(c(0, 0.2, 1), c(0.1, 0, 3)) # 0.05
log_eps <- function(x, y) {
  values <- c(x, y)

  if (any(values < 0) || !any(values > 0)) {
    return(NA_real_)
  }

  min(values[values > 0]) / 2
}

# 3. map_difference() ----

#' How Much, and How, an Experiment's Map Differs from a Baseline
#'
#' The Pontius (2022) components of the difference D = y - x,
#' with Pearson r and the slope of y on x. A second row gives r
#' and the slope on log(x + eps) and log(y + eps); its difference
#' columns are NA, since MD and MAD are read on the response
#' scale.
#'
#' @param x Numeric. The baseline (reference) map, one value per
#'   cell.
#' @param y Numeric. The experiment's map, same cells and order.
#' @param stratum Vector or NULL. A stratum per cell, for the
#'   across / within split of allocation. NA is a stratum of its
#'   own. NULL is one stratum, so `allocation_across` is 0.
#' @param weights Numeric or NULL. Cell weights (e.g. AreaKm2);
#'   NULL weights every cell equally, as Pontius does.
#' @param eps Numeric or NULL. The log-scale offset; NULL takes
#'   half the smallest positive value across both maps.
#' @return A data.table of two rows (`scale` "response", "log"):
#'   `n`, `na_mismatch`, `n_strata`, `weighted`, `mean_x`,
#'   `mean_y`, `md`, `mad`, `quantity`, `allocation`,
#'   `allocation_across`, `allocation_within`, `allocation_share`,
#'   `correlation`, `slope`, `eps`.
#'
#' @example # Example usage of the function
#' # x <- c(8, 9, 11, 12)
#' # map_difference(x, x + c(-7, -7, 1, 1))
#' # # md -3, mad 4, quantity 3, allocation 1, slope 3.4
map_difference <- function(x, y, stratum = NULL, weights = NULL,
                           eps = NULL) {
  # Step 1: Check the inputs and pair the cells
  paired <- paired_cells(x, y, weights, stratum = stratum)
  keep <- paired$keep
  x <- x[keep]
  y <- y[keep]
  w <- paired$w[keep]
  total <- sum(w)
  d <- y - x

  # Step 2: Overall amount of difference
  md <- sum(w * d) / total
  mad <- sum(w * abs(d)) / total
  quantity <- abs(md)

  # Step 3: Allocation across and within strata. A stratum's
  # signed sum cancels within it; what is left of it across
  # strata, beyond the overall quantity, is allocation across.
  strata <- if (is.null(stratum)) {
    rep("all", length(d))
  } else {
    addNA(factor(stratum[keep]), ifany = TRUE)
  }
  net_by_stratum <- tapply(w * d, strata, sum)
  net_by_stratum <- net_by_stratum[!is.na(net_by_stratum)]
  across <- (sum(abs(net_by_stratum)) - abs(sum(w * d))) / total
  within <- (sum(w * abs(d)) - sum(abs(net_by_stratum))) / total

  # Step 4: Pattern and gradient, on both scales
  response <- weighted_moments(x, y, w)

  if (response$constant_x || response$constant_y) {
    lost <- if (response$constant_x) {
      "correlation and slope are"
    } else {
      "correlation is"
    }
    warning(
      "One map is constant over the compared cells, so the ",
      lost, " NA.",
      call. = FALSE
    )
  }

  eps <- eps %||% log_eps(x, y)
  logged <- if (is.na(eps)) {
    list(mean_x = NA_real_, mean_y = NA_real_,
         correlation = NA_real_, slope = NA_real_)
  } else {
    weighted_moments(log(x + eps), log(y + eps), w)
  }

  # Step 5: One row per scale
  shared <- list(
    n = length(d),
    na_mismatch = paired$na_mismatch,
    n_strata = length(net_by_stratum),
    weighted = !is.null(weights)
  )

  rbind(
    data.table(
      scale = "response", as.data.table(shared),
      mean_x = response$mean_x, mean_y = response$mean_y,
      md = md, mad = mad, quantity = quantity,
      allocation = mad - quantity,
      allocation_across = across,
      allocation_within = within,
      allocation_share = if (mad == 0) {
        NA_real_
      } else {
        (mad - quantity) / mad
      },
      correlation = response$correlation, slope = response$slope,
      eps = eps
    ),
    data.table(
      scale = "log", as.data.table(shared),
      mean_x = logged$mean_x, mean_y = logged$mean_y,
      md = NA_real_, mad = NA_real_, quantity = NA_real_,
      allocation = NA_real_, allocation_across = NA_real_,
      allocation_within = NA_real_, allocation_share = NA_real_,
      correlation = logged$correlation, slope = logged$slope,
      eps = eps
    )
  )
}

# 4. map_difference_zonal() ----

#' Where the Difference Lies: MD and MAD by Zone
#'
#' Per zone, the zone's own MD and MAD, and its contribution to
#' the provincial values: a zone's contributions are its sums
#' over the provincial total weight, so over the zones of one
#' variable they add up to the provincial MD and MAD. Cells with
#' no zone are kept as zone NA, so the sums still close.
#'
#' @param x,y Numeric. The baseline and experiment maps, as
#'   map_difference().
#' @param zones A data.frame of one or more zone columns (e.g.
#'   NrName, NsrName, LufName), one row per cell.
#' @param weights Numeric or NULL, as map_difference().
#' @return A data.table, one row per zone variable and zone:
#'   `zone_var`, `zone`, `n_zone`, `md_zone`, `mad_zone`,
#'   `md_contribution`, `mad_contribution`, `weighted`.
#'
#' @example # Example usage of the function
#' # map_difference_zonal(
#' #   x, y, grid$cells[, c("NrName", "NsrName", "LufName")]
#' # )
map_difference_zonal <- function(x, y, zones, weights = NULL) {
  if (!is.data.frame(zones) || ncol(zones) == 0 ||
        is.null(names(zones)) || any(!nzchar(names(zones)))) {
    stop("`zones` must be a data.frame of named zone columns.",
         call. = FALSE)
  }

  # Step 1: Check the inputs and pair the cells
  paired <- paired_cells(x, y, weights, zones = zones)
  keep <- paired$keep
  w <- paired$w[keep]
  d <- y[keep] - x[keep]
  total <- sum(w)

  # Step 2: Sums by zone, one zone variable at a time
  rbindlist(lapply(names(zones), function(zone_var) {
    cells <- data.table(
      zone = as.character(zones[[zone_var]][keep]),
      w = w, wd = w * d, wad = w * abs(d)
    )

    by_zone <- cells[, list(
      n_zone = .N,
      weight = sum(w),
      sum_d = sum(wd),
      sum_abs_d = sum(wad)
    ), by = "zone"]
    setorderv(by_zone, "zone", na.last = TRUE)

    by_zone[, list(
      zone_var = zone_var,
      zone = zone,
      n_zone = n_zone,
      md_zone = sum_d / weight,
      mad_zone = sum_abs_d / weight,
      md_contribution = sum_d / total,
      mad_contribution = sum_abs_d / total,
      weighted = !is.null(weights)
    )]
  }))
}

# End of script ----
