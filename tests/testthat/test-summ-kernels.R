test_that("mean-only weighted summaries retain the detailed arithmetic", {
  d <- data.frame(
    g = rep(1:6, each = 2),
    x = c(1, 4, -4, 4, 1e308, 0, 1, 1, 2, 3, Inf, 7),
    w = c(0.5, 1, 1, 1, 1e-308, 1e308, 1e308, 1e308, 0, 0, 0, 1)
  )
  for (type in c("analytic", "frequency")) {
    if (type == "frequency") {
      d$w <- ceiling(d$w)
    }
    one <- summ(d, x, .by = g, .wt = w, .wt_type = type, .stat = "mean")
    more <- summ(
      d,
      x,
      .by = g,
      .wt = w,
      .wt_type = type,
      .stat = c("mean", "n")
    )
    expect_identical(one$mean, more$mean)
    expect_identical(1 / one$mean, 1 / more$mean)
  }
})

test_that("compact weighted means reproduce the general route in input order", {
  d <- data.frame(g = c(1L, NA, 0L, 0L, NA, 1L), x = c(3, 7, NA, 2, 8, 5))
  for (w in list(c(0, 1, 2, 0, 3, 0.5), rep(0, 6), rep(c(1e-308, 1e308), 3))) {
    for (type in c("frequency", "analytic")) {
      weights <- if (type == "frequency") ceiling(w) else w
      z <- summ(
        d,
        x,
        .by = g,
        .wt = weights,
        .wt_type = type,
        .stat = "mean",
        .sort = FALSE
      )
      ref <- summ(
        d,
        x,
        .by = g,
        .wt = weights,
        .wt_type = type,
        .stat = c("mean", "n"),
        .sort = FALSE
      )
      expect_identical(z$g, ref$g)
      expect_identical(z$mean, ref$mean)
    }
  }
})

test_that("compact summaries keep warnings, variable order and key order", {
  d <- data.frame(g = c(2L, 1L, NA, 1L), a = c(NA, 4, 1, 3), b = 1:4)
  actual <- summ(
    d,
    dplyr::all_of(c("b", "a")),
    .by = g,
    .stat = c("n", "mean", "sd")
  )
  expect_identical(actual$variable, rep(c("b", "a"), 3))
  expect_identical(actual$g, rep(c(1L, 2L, NA), each = 2))
  expect_identical(actual$n, c(2L, 2L, 1L, 0L, 1L, 1L))
  d$a <- NA_real_
  expect_warning(summ(d, a, .by = g, .stat = "mean"), "entirely missing")
})

test_that("grouped defaults preserve exact distinct identities and extrema", {
  d <- data.frame(
    g = rep(c(2L, 1L, NA), each = 4),
    x = c(
      -0,
      0,
      1,
      1 + .Machine$double.eps,
      Inf,
      Inf,
      -Inf,
      NaN,
      rep(NA_real_, 4)
    ),
    y = rep(c(2L, 1L, 2L, NA), 3)
  )
  result <- summ(d, .by = g, .sort = FALSE)
  d$g <- as.double(d$g)
  reference <- summ(d, .by = g, .sort = FALSE)
  reference$g <- as.integer(reference$g)
  expect_identical(result, reference)
  expect_identical(1 / result$min, 1 / reference$min)
})

test_that("late groups, all-missing items and extreme values retain the fallback results", {
  d <- data.frame(
    g = rep(c(1L, 2L), each = 6000),
    k = rep(c("alpha", NA_character_), 6000),
    x = rep(c(1, -1, NA, 2), 3000)
  )
  for (v in list(d$x, rep(NA_real_, 12000), rep(.Machine$double.xmax, 12000))) {
    d$x <- v
    ref <- d
    ref$g <- as.double(ref$g)
    s <- c("n", "mean", "sd")
    if (all(is.na(v))) {
      expect_warning(
        a <- summ(d, x, .by = c(g, k), .stat = s),
        "entirely missing"
      )
      expect_warning(
        b <- summ(ref, x, .by = c(g, k), .stat = s),
        "entirely missing"
      )
    } else {
      a <- summ(d, x, .by = c(g, k), .stat = s)
      b <- summ(ref, x, .by = c(g, k), .stat = s)
    }
    b$g <- as.integer(b$g)
    expect_identical(a, b)
  }
})

test_that("compact pairs keep first-seen keys and corrected means", {
  d <- data.frame(
    g = rep(c(3L, 1L, NA_integer_, 2L), 3000),
    f = rep(c("b", "a", "a"), 4000),
    x = 1e16 + (seq_len(12000) %% 19L) * 2,
    y = rep(c(1L, 0L, NA), 4000)
  )
  for (keys in list(c("g", "f"), c("f", "g"))) {
    s <- c("sd", "mean", "n")
    z <- summ(d, x, y, .by = tidyselect::all_of(keys), .stat = s, .sort = FALSE)
    ref <- d
    ref$g <- as.double(ref$g)
    expected <- summ(
      ref,
      x,
      y,
      .by = tidyselect::all_of(keys),
      .stat = s,
      .sort = FALSE
    )
    expected$g <- as.integer(expected$g)
    expect_identical(z, expected)
  }
})

test_that("parallel summaries preserve order, signed zeros and extreme arithmetic", {
  old <- options(tidystata.threads = 1L)
  on.exit(options(old))
  i <- seq_len(100000L)
  d <- data.frame(
    g = rep(c(8:1, NA_integer_, 0L), 10000),
    x = rep(c(-0, 0, NA_real_, NaN, 1e16, -1e16, 1), length.out = length(i)),
    y = as.double(i %% 113L),
    z = rep(c(.Machine$double.xmax, Inf, -Inf, -0, NA_real_), 20000)
  )
  compute <- function() {
    list(
      summ(d, .by = g, .sort = FALSE),
      summ(d, x, y, .by = g, .stat = c("mean", "sd")),
      summ(d, y, .by = g, .stat = "mean")
    )
  }
  expected <- compute()
  options(tidystata.threads = 2L)
  actual <- compute()
  expect_identical(actual, expected)
  expect_identical(1 / actual[[1]]$min, 1 / expected[[1]]$min)
})

test_that("native summaries and correlations retain results across uneven worker blocks", {
  old <- options(tidystata.threads = 1L)
  on.exit(options(old))
  i <- seq_len(100003L)
  d <- data.frame(
    x = rep(c(NA_integer_, 1:9), length.out = length(i)),
    y = i %% 17L,
    z = i %% 3L
  )
  a <- data.frame(g = i %% 23L, x = as.double(d$x), y = as.double(d$y))
  run <- function() {
    list(summ(a, .by = g), summ(a, .by = g, .stat = c("mean", "sd")), corr(d))
  }
  ref <- run()
  options(tidystata.threads = 2L)
  expect_identical(run(), ref)
})

test_that("ungrouped summaries match the same rows summarised as one group", {
  d <- tibble::tibble(
    b = c(2, NA, 4, 8),
    a = c(3L, 1L, 2L, NA),
    f = c(TRUE, NA, FALSE, TRUE),
    k = "all"
  )
  attr(d, "note") <- "kept"
  for (stat in list(character(), c("sd", "n", "p50", "missing"), "type")) {
    plain <- summ(d, b, a, f, .stat = stat)
    grouped <- summ(d, b, a, f, .by = k, .stat = stat)
    expect_identical(plain$variable, c("b", "a", "f"))
    expect_identical(as.list(plain), as.list(grouped)[names(grouped) != "k"])
    expect_s3_class(plain, "tbl_df", exact = FALSE)
    expect_lt(.row_names_info(plain), 0L)
    expect_lt(.row_names_info(grouped), 0L)
  }
  expect_identical(
    names(summ(d, b, a, .stat = c("sd", "n", "p50", "missing"))),
    c("variable", "type", "sd", "n", "p50", "missing")
  )
  expect_identical(
    class(summ(as.data.frame(d), b, a, .by = k)),
    "data.frame"
  )
})

test_that("choices are checked unless they are defaults or exact matches", {
  d <- tibble::tibble(x = 1:3)
  for (choice in list("tab", NA_character_, c("table", "list"), 1)) {
    expect_error(summ(d, x, .type = choice), "`.type` must be")
    expect_error(
      summ(d, x, .duration_format = choice),
      "`.duration_format` must"
    )
    expect_error(summ(d, x, .wt_type = choice), "`.wt_type` must be")
  }
  expect_error(summ(d, x, .stat = c("n", "bad")), "Unsupported statistic: bad")
  expect_error(summ(d, x, .stat = NA_character_), "`.stat` must be")
  expect_identical(summ(d, x, .type = "list"), summ(d, x))
  expect_identical(
    summ(d, x, .stat = c("n", "mean", "n")),
    summ(d, x, .stat = c("n", "mean"))
  )
})

test_that("missing and labelled columns still give their notes", {
  d <- tibble::tibble(x = 1:2, empty = c(NA_real_, NA), f = factor(c("a", "b")))
  expect_warning(summ(d, x, empty), "empty is entirely missing")
  expect_message(summ(d, x, f), "f is a factor")
  expect_no_message(expect_no_warning(summ(d, x)))
})

test_that("text groups are ordered as arrange() orders them", {
  key <- c(
    "b",
    "B",
    "",
    NA,
    "a10",
    "a2",
    "\u00e9",
    "\u4e2d",
    " a",
    "b",
    "Z",
    ""
  )
  latin <- iconv("\u00e9", "UTF-8", "latin1")
  d <- tibble::tibble(k = c(key, latin), y = seq_along(k), x = rev(y) / 2)
  for (stat in list(character(), c("n", "mean", "sd"), "p50")) {
    out <- summ(d, y, x, .by = k, .stat = stat)
    unsorted <- summ(d, y, x, .by = k, .stat = stat, .sort = FALSE)
    expect_identical(out, dplyr::arrange(unsorted, k))
    expect_identical(out$variable, rep(c("y", "x"), nrow(out) / 2))
  }
  expect_identical(out$k[c(1, nrow(out))], c("", NA))
})
