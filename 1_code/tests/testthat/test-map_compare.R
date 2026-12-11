# ---
# title: Tests - Map Difference Metrics
# author: Brendan Casey
# created: 2026-11-20
# inputs: none; the loaded framework
# outputs: none; testthat results
# notes:
#   - harness/map_compare.R: the Pontius (2022) components, r and
#     the slope, the stratified split of allocation and the zonal
#     contributions. Expected values are worked by hand from
#     Pontius Table 8.1 (x = 8, 9, 11, 12) and small strata.
#   - No grid or data needed. Run through 1_code/tests/run_tests.R.
# ---

tol <- 1e-10
pontius_x <- c(8, 9, 11, 12)

response_row <- function(...) {
  out <- map_difference(...)
  out[out$scale == "response", ]
}

test_that("Pontius Table 8.1 series give the hand-worked values", {
  # Series A and E share their centred values, so r and the slope
  # are the same: cov 34/4, var(x) 10/4, var(y) 122/4
  r_ae <- 34 / sqrt(1220)

  a <- response_row(pontius_x, pontius_x + c(-4, -4, 4, 4))
  expect_equal(a$md, 0, tolerance = tol)
  expect_equal(a$mad, 4, tolerance = tol)
  expect_equal(a$quantity, 0, tolerance = tol)
  expect_equal(a$allocation, 4, tolerance = tol)
  expect_equal(a$correlation, r_ae, tolerance = tol)
  expect_equal(a$slope, 3.4, tolerance = tol)
  expect_equal(round(a$correlation, 4), 0.9734)

  e <- response_row(pontius_x, pontius_x + c(-7, -7, 1, 1))
  expect_equal(e$md, -3, tolerance = tol)
  expect_equal(e$mad, 4, tolerance = tol)
  expect_equal(e$quantity, 3, tolerance = tol)
  expect_equal(e$allocation, 1, tolerance = tol)
  expect_equal(e$correlation, r_ae, tolerance = tol)
  expect_equal(e$slope, 3.4, tolerance = tol)

  i <- response_row(pontius_x, pontius_x - 4)
  expect_equal(i$md, -4, tolerance = tol)
  expect_equal(i$mad, 4, tolerance = tol)
  expect_equal(i$quantity, 4, tolerance = tol)
  expect_equal(i$allocation, 0, tolerance = tol)
  expect_equal(i$correlation, 1, tolerance = tol)
  expect_equal(i$slope, 1, tolerance = tol)
})

test_that("allocation splits across and within strata", {
  x <- rep(10, 4)
  stratum <- c(1, 1, 2, 2)

  # x is constant here, so r and the slope warn; only the
  # difference components are under test
  one <- suppressWarnings(response_row(
    x, x + c(2, 2, -1, -3), stratum = stratum
  ))
  expect_equal(one$md, 0, tolerance = tol)
  expect_equal(one$mad, 2, tolerance = tol)
  expect_equal(one$allocation_across, 2, tolerance = tol)
  expect_equal(one$allocation_within, 0, tolerance = tol)
  expect_equal(one$n_strata, 2L)

  two <- suppressWarnings(response_row(
    x, x + c(2, -2, 1, 1), stratum = stratum
  ))
  expect_equal(two$md, 0.5, tolerance = tol)
  expect_equal(two$mad, 1.5, tolerance = tol)
  expect_equal(two$allocation_across, 0, tolerance = tol)
  expect_equal(two$allocation_within, 1, tolerance = tol)
})

test_that("quantity + across + within == mad on random data", {
  set.seed(20261120)
  n <- 500
  x <- stats::rgamma(n, 2)
  y <- x * stats::runif(n, 0.5, 1.8) + stats::rnorm(n, 0, 0.3)
  stratum <- sample(letters[1:5], n, replace = TRUE)

  for (weights in list(NULL, stats::runif(n, 0.2, 1))) {
    out <- response_row(x, y, stratum = stratum, weights = weights)
    expect_equal(
      out$quantity + out$allocation_across + out$allocation_within,
      out$mad, tolerance = tol
    )
    expect_equal(out$allocation_across + out$allocation_within,
                 out$allocation, tolerance = tol)
    expect_true(out$allocation_across >= -tol)
    expect_true(out$allocation_within >= -tol)
  }

  # One stratum leaves nothing across strata
  flat <- response_row(x, y)
  expect_equal(flat$allocation_across, 0, tolerance = tol)
  expect_equal(flat$allocation_within, flat$allocation,
               tolerance = tol)
  expect_equal(flat$n_strata, 1L)
})

test_that("swapping x and y flips md and changes only the slope", {
  y <- pontius_x + c(-7, -7, 1, 1)
  forward <- response_row(pontius_x, y)
  back <- response_row(y, pontius_x)

  expect_equal(back$md, -forward$md, tolerance = tol)
  expect_equal(back$mad, forward$mad, tolerance = tol)
  expect_equal(back$quantity, forward$quantity, tolerance = tol)
  expect_equal(back$correlation, forward$correlation,
               tolerance = tol)
  # x on y: cov / var(y) = 34 / 122
  expect_equal(back$slope, 34 / 122, tolerance = tol)
  expect_false(isTRUE(all.equal(back$slope, forward$slope)))
})

test_that("equal weights match the unweighted call", {
  set.seed(1)
  x <- stats::runif(50)
  y <- x + stats::rnorm(50, 0.1, 0.2)
  stratum <- rep(1:5, 10)
  plain <- map_difference(x, y, stratum = stratum)
  weighted <- map_difference(x, y, stratum = stratum,
                             weights = rep(3, 50))

  numbers <- setdiff(names(plain), c("scale", "weighted"))
  expect_equal(as.list(weighted[, numbers, with = FALSE]),
               as.list(plain[, numbers, with = FALSE]),
               tolerance = tol)
  expect_true(all(weighted$weighted))
  expect_false(any(plain$weighted))
})

test_that("weights count a cell in proportion", {
  # Weight 2 on a cell is the same as the cell twice
  x <- c(1, 2, 3)
  y <- c(2, 2, 5)
  weighted <- response_row(x, y, weights = c(2, 1, 1))
  doubled <- response_row(c(1, x), c(2, y))
  for (k in c("md", "mad", "quantity", "correlation", "slope")) {
    expect_equal(weighted[[k]], doubled[[k]], tolerance = tol)
  }
})

test_that("edge cases fail or warn informatively", {
  expect_error(map_difference(c(NA, 1), c(2, NA)),
               "nothing to compare")
  expect_error(map_difference(c(NA_real_, NA), c(NA_real_, NA)),
               "nothing to compare")
  expect_error(map_difference(c(1, 2, 3), c(1, 2)),
               "differ in length")
  expect_error(map_difference(c(1, 2), c("a", "b")), "numeric")
  expect_error(map_difference(c(1, 2), c(1, 2), stratum = 1),
               "`stratum`")
  expect_error(map_difference(c(1, 2), c(1, 2), weights = c(1, -1)),
               "not negative")
  expect_error(map_difference(c(1, 2), c(1, 2), weights = c(0, 0)),
               "sum to zero")

  # A constant baseline: no correlation and no slope
  expect_warning(
    constant <- map_difference(rep(0.1, 3), c(1, 2, 3)),
    "correlation and slope are NA"
  )
  expect_true(all(is.na(constant$correlation)))
  expect_true(all(is.na(constant$slope)))

  # A constant experiment: the slope (0) is still defined
  expect_warning(
    flat_y <- response_row(c(1, 2, 3), rep(5, 3)),
    "correlation is NA"
  )
  expect_equal(flat_y$slope, 0, tolerance = tol)

  # Identical maps: no difference, so no allocation share
  same <- response_row(pontius_x, pontius_x)
  expect_equal(same$mad, 0)
  expect_true(is.na(same$allocation_share))
  expect_equal(same$correlation, 1, tolerance = tol)
  expect_equal(same$slope, 1, tolerance = tol)
})

test_that("cells NA on one side are counted, not compared", {
  out <- response_row(c(1, 2, NA, 4, NA), c(1, NA, 3, 5, NA))
  expect_equal(out$n, 2L)
  expect_equal(out$na_mismatch, 2L)
  expect_equal(out$md, 0.5, tolerance = tol)

  # An NA stratum is a stratum of its own, so mad is unchanged
  x <- c(1, 2, 3, 4)
  y <- c(2, 1, 5, 4)
  plain <- response_row(x, y)
  split <- response_row(x, y, stratum = c("a", NA, "b", NA))
  expect_equal(split$mad, plain$mad, tolerance = tol)
  expect_equal(split$n_strata, 3L)
})

test_that("the log row shares one offset across both maps", {
  x <- c(0, 0.2, 1, 4)
  y <- c(0.1, 0, 3, 8)
  out <- map_difference(x, y)
  log_row <- out[out$scale == "log", ]

  # 1% of the baseline's mean (1.3), for both maps
  expect_equal(out$scale, c("response", "log"))
  expect_equal(unique(out$eps), 0.013, tolerance = tol)
  expect_equal(log_row$correlation,
               stats::cor(log(x + 0.013), log(y + 0.013)),
               tolerance = tol)

  # The weighted mean, when weighted
  weighted <- map_difference(x, y, weights = c(3, 1, 1, 1))
  expect_equal(unique(weighted$eps), 0.01 * 5.2 / 6,
               tolerance = tol)

  # Cells at a numerical floor (2.2e-16 on one side, 0 on the
  # other, as in the exp_001 vs exp_000 maps) must not set the
  # log-scale r. Without them r is 0.757; an offset of half the
  # smallest positive value made it 0.987.
  set.seed(11)
  cells_x <- stats::rgamma(500, 1.5, 6)
  cells_y <- cells_x * exp(stats::rnorm(500, 0, 0.8))
  floored <- map_difference(c(rep(2.2e-16, 10), cells_x),
                            c(rep(0, 10), cells_y))
  without <- stats::cor(log(cells_x), log(cells_y))
  expect_lt(
    abs(floored$correlation[floored$scale == "log"] - without), 0.1
  )
  expect_true(all(is.na(unlist(
    log_row[, c("md", "mad", "quantity"), with = FALSE]
  ))))

  # A given eps is used as is
  expect_equal(unique(map_difference(x, y, eps = 1)$eps), 1)

  # Negative values have no log scale
  negative <- map_difference(c(-1, 2, 3), c(1, 2, 4))
  expect_true(all(is.na(negative$eps)))
  expect_true(is.na(negative$correlation[negative$scale == "log"]))

  # An all-zero baseline has no offset either
  expect_true(all(is.na(suppressWarnings(
    map_difference(c(0, 0, 0), c(1, 2, 3))
  )$eps)))
})

test_that("zonal contributions add up to the provincial values", {
  set.seed(42)
  n <- 300
  x <- stats::rgamma(n, 2)
  y <- x + stats::rnorm(n, 0.2, 0.5)
  y[sample(n, 10)] <- NA
  zones <- data.frame(
    NrName = sample(c("Boreal", "Parkland", "Grassland"), n,
                    replace = TRUE),
    LufName = sample(c("Lower Peace", "Red Deer", NA), n,
                     replace = TRUE)
  )

  for (weights in list(NULL, stats::runif(n, 0.5, 1))) {
    province <- response_row(x, y, weights = weights)
    zonal <- map_difference_zonal(x, y, zones, weights = weights)

    expect_setequal(unique(zonal$zone_var), c("NrName", "LufName"))

    for (v in unique(zonal$zone_var)) {
      part <- zonal[zonal$zone_var == v, ]
      expect_equal(sum(part$md_contribution), province$md,
                   tolerance = tol)
      expect_equal(sum(part$mad_contribution), province$mad,
                   tolerance = tol)
      expect_equal(sum(part$n_zone), province$n)
    }
  }

  # Cells with no zone are kept as zone NA
  luf <- zonal[zonal$zone_var == "LufName", ]
  expect_true(anyNA(luf$zone))

  # A zone's own MD is its cells' mean difference
  keep <- !is.na(y) & zones$NrName == "Boreal"
  boreal <- map_difference_zonal(x, y, zones["NrName"])
  expect_equal(boreal$md_zone[boreal$zone == "Boreal"],
               mean(y[keep] - x[keep]), tolerance = tol)
})

test_that("map_difference_zonal() checks its zones", {
  expect_error(
    map_difference_zonal(c(1, 2, 3), c(1, 2, 3), c("a", "b")),
    "data.frame"
  )
  expect_error(
    map_difference_zonal(c(1, 2, 3), c(1, 2, 3),
                         data.frame(z = c("a", "b"))),
    "`zones`"
  )
})
