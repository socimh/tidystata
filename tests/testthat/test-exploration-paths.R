test_that("short integer tables preserve missing rows and bare selections", {
  d <- data.frame(g = c(1L, NA, 1L, 1L), x = c(NA, 1L, 0L, 1L), y = NA_integer_)
  for (frame in list(d, tibble::as_tibble(d))) {
    expect_identical(tab(frame, y), tab(frame, y, .missing = TRUE))
    expect_identical(tab(frame, x), tab(frame, x, .missing = TRUE))
    expect_identical(
      tab1(frame, .by = g),
      tab1(frame, .by = g, .missing = TRUE)
    )
  }
})

test_that("weighted means reset each group and retain empty groups", {
  d <- data.frame(
    g = c(NA, 2L, 0L, NA, 2L),
    x = c(NA, 2, NA, 4, 8),
    y = c(2, NA, 9, 8, 4),
    w = c(1, 2, 3, 2, 1)
  )
  actual <- tabstat(d, x, y, .by = g, .wt = w, .sort = FALSE)
  expect_identical(actual$g, rep(c(NA_integer_, 2L, 0L), each = 2L))
  expect_identical(actual$mean, c(4, 6, 4, 4, NA, 9))
  d$x <- rep(NA_real_, nrow(d))
  expect_warning(tabstat(d, x, .by = g, .wt = w), "entirely missing")
})

test_that("compact integer tables match the general path", {
  for (size in c(0L, 8L, 9999L, 10000L)) {
    d <- data.frame(
      g = rep_len(c(0L, 1L, NA_integer_), size),
      x = rep_len(c(NA_integer_, -1L, 2L, 0L), size),
      w = rep_len(c(1L, 2L), size)
    )
    expect_identical(tab(d, x), tab(d, x, .drop = FALSE))
    expect_identical(
      tab(d, x, .by = g, .wt = w),
      tab(d, x, .by = g, .wt = w, .drop = FALSE)
    )
    expect_identical(tab1(d, x, .by = g), tab1(d, x, .by = g, .drop = FALSE))
  }
})

test_that("grouped counts retain partial missingness and duplicate frequencies", {
  d <- data.frame(
    g = rep(c(2L, 1L, 1L, 2L), 3000),
    x = rep(c(0L, 1L, 1L, 1L), 3000),
    y = rep(c(1, NA, 2, 3), 3000)
  )
  expect_identical(
    duplicates_report(d, g, x),
    duplicates_report(d[order(d$g, d$x), ], g, x)
  )
  expect_identical(
    misstable(d, x, y, .by = g),
    misstable(d, y, .by = g, .all = TRUE)
  )
  expect_message(misstable(d, x, .by = g), "No missing values")
})

test_that("row means apply the minimum to observed answers", {
  d <- data.frame(a = c(1L, 2L, NA, NA), b = c(3, NA, 4, NA))
  expect_identical(row_mean(d, .min_n = 1), row_mean(d))
  expect_identical(row_mean(d, .min_n = 2), c(2, NA, NA, NA))
  expect_error(row_mean(d, .min_n = 3), "can't exceed")
  expect_identical(row_mean(d, na.rm = FALSE, .min_n = 1), c(2, NA, NA, NA))
  expect_identical(row_mean(d[0, ], .min_n = 2), numeric())
  for (invalid in list(NA, 0, -1, 1.5, Inf, c(1, 2), "2")) {
    expect_error(row_mean(d, .min_n = invalid))
  }

  d$b <- haven::labelled_spss(
    c(3, 99, haven::tagged_na("a"), 1),
    na_values = 99
  )
  grouped <- dplyr::group_by(d, g = c(1, 2, 1, 2))
  result <- dplyr::mutate(grouped, score = row_mean(a, b, .min_n = 2))
  expect_identical(result$score, c(2, NA, NA, NA))
  dates <- data.frame(
    a = as.Date("2025-01-01") + c(0, NA),
    b = as.Date("2025-01-03")
  )
  expect_identical(
    row_mean(dates, .min_n = 2),
    as.Date("2025-01-02") + c(0, NA)
  )
})

test_that("whole-valued and continuous quartiles retain midpoint rules", {
  x <- rep(-500:499, 4)
  for (v in list(x, as.double(x), x / 3, x + 2^32)) {
    s <- summ(v, .stat = c("q1", "median", "q3"))
    expected <- stats::quantile(v, c(.25, .5, .75), type = 2, names = FALSE)
    expect_equal(c(s$q1, s$median, s$q3), expected)
  }
})

paired_means_data <- function() {
  data.frame(
    a = rep(c("b", "a", NA_character_, "b"), 3000),
    b = rep(c(1L, 2L, NA_integer_, 2L), 3000),
    x = rep(c(1e16, NA, 2, 4, -1e16, NA, 3, 7, 1, NA, 4, 5), 1000)
  )
}

test_that("paired means match base R for values that cancel", {
  skip_if_r_without_long_double()
  d <- paired_means_data()
  actual <- summ(d, x, .by = c(a, b), .stat = "mean", .sort = FALSE)
  expect_identical(actual$mean[1], mean(d$x[seq(1, nrow(d), 4)]))
})

test_that("paired means retain missing keys and order", {
  d <- paired_means_data()
  actual <- summ(d, x, .by = c(a, b), .stat = "mean", .sort = FALSE)
  expect_identical(actual$a, d$a[1:4])
  expect_identical(actual$b, d$b[1:4])
  expect_identical(actual$mean[2:4], c(NA, 3, mean(c(4, 7, 5))))
  expect_identical(
    tabstat(d, .by = c(b, a)),
    tabstat(d, .by = tidyselect::all_of(c("b", "a")))
  )
})

test_that("short grouped tables preserve counts and missing denominators", {
  d <- data.frame(
    g = c(1L, 1L, 1L, 2L, 2L, 2L),
    q = c(2L, NA, 1L, 2L, 1L, NA),
    w = c(2L, 3L, 0L, 1L, 3L, 0L)
  )
  a <- tab1(d, .by = g, .wt = w)
  expect_named(a, "q")
  expect_identical(a, tab1(d, -c(g, w), .by = g, .wt = w))
  expect_identical(a$q$n, c(2, 3, 3, 1))
  expect_identical(a$q$valid, c(100, NA, 75, 25))
  expect_error(tab(d, q, .wt = w / 2), "whole numbers")
  expect_error(tab(d, q, .wt = -w), "negative")
  expect_message(tab(d, q, .wt = replace(w, 1, NA)), "missing weights")
})
