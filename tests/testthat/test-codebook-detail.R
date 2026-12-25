test_that("detailed codebooks preserve selection and default schemas", {
  d <- data.frame(a = c(1, NA), b = c("x", ""))
  z <- codebook(d, .detail = TRUE)
  expect_equal(z$miss_n, c(1, 1))
  expect_equal(z$miss_pct, c(50, 50))
  expect_identical(z[names(codebook(d))], codebook(d))
  expect_named(
    z,
    c(
      names(codebook(d)),
      c("mean", "sd", "min", "median", "max", "top", "top_n"),
      c("empty", "min_length", "max_length")
    )
  )
  expect_true(all(is.na(codebook(d[0, ], .detail = TRUE)$miss_pct)))
  expect_identical(
    codebook(d, dplyr::starts_with("zzz"), .detail = TRUE),
    codebook(d, dplyr::starts_with("zzz"))
  )
  expect_error(codebook(d, .detail = 1), "logical|TRUE")
})

test_that("detailed codebooks retain typed ranges and respect categorical order", {
  d <- tibble::tibble(
    x = c(2, NA, 4),
    f = factor(c("a", "b", NA), levels = c("b", "a")),
    txt = c("abc", "", "abc"),
    flag = c(TRUE, FALSE, NA),
    day = as.Date("2020-01-01") + 1:3,
    stamp = as.POSIXct("2020-01-01", tz = "UTC") + 1:3,
    code = haven::labelled_spss(c(1, 1, 9), c(Yes = 1), na_values = 9)
  )
  z <- codebook(dplyr::group_by(d, f), .detail = TRUE)
  expect_false(dplyr::is_grouped_df(z))
  expect_identical(z$variable, names(d))
  expect_equal(z$mean, c(3, rep(NA_real_, 6)))
  expect_equal(z$sd[1], sqrt(2))
  expect_equal(z$median[1], 3)
  expect_equal(z$top[c(2, 3, 7)], c("b", "abc", "Yes"))
  expect_equal(z$miss_n[7], 1)
  expect_equal(z$empty[3], 1)
  expect_equal(z$min_length[3], 3)
  expect_equal(z$max_length[3], 3)
  expect_equal(z$true_pct[4], 50)
  expect_identical(z$date_min[5], d$day[1])
  expect_equal(z$datetime_max[6], d$stamp[3])
  expect_identical(names(codebook(d[0, ], .detail = TRUE)), names(z))
  expect_true(all(is.na(codebook(d[0, ], .detail = TRUE)$mean)))
  expect_equal(codebook(d, doubled = x * 2, .detail = TRUE)$mean, 6)
})

test_that("wide codebooks agree with narrow ones in mixed surveys", {
  d <- data.frame(
    value = c(1L, NA, -2147483647L, 2147483647L, 2L),
    blank = rep(NA_integer_, 5),
    tied = c(4L, 2L, 4L, 2L, NA),
    day = as.Date("2020-01-01") + 0:4,
    group = factor(c("b", "a", NA, "a", "b")),
    text = c("a", "a", "b", NA, ""),
    flag = c(TRUE, TRUE, NA, FALSE, FALSE)
  )
  attr(d$value, "label") <- "Measurement"
  wide <- d[rep(seq_along(d), 40L)]
  detailed <- function(data) codebook(data, .detail = TRUE)
  for (fun in list(detailed, codebook)) {
    expect_identical(fun(wide)[seq_along(d), ], fun(d))
    expect_identical(fun(wide[0L, ])[seq_along(d), ], fun(d[0L, ]))
  }
})

test_that("detailed codebooks show only columns for types in the data", {
  base <- names(codebook(data.frame(x = 1)))
  extra <- function(...) {
    setdiff(names(codebook(tibble::tibble(...), .detail = TRUE)), base)
  }
  expect_identical(extra(x = 1L), c("mean", "sd", "min", "median", "max"))
  expect_identical(extra(x = NA_real_), c("mean", "sd", "min", "median", "max"))
  expect_identical(extra(x = factor("a")), c("top", "top_n"))
  expect_identical(
    extra(x = haven::labelled(1, c(Yes = 1))),
    c("top", "top_n")
  )
  expect_identical(
    extra(x = TRUE),
    c("true_n", "false_n", "true_pct", "false_pct")
  )
  expect_identical(extra(x = Sys.Date()), c("date_min", "date_max"))
  expect_identical(extra(x = Sys.time()), c("datetime_min", "datetime_max"))
  expect_identical(
    extra(x = list(1), y = as.difftime(1, units = "mins")),
    character()
  )
})

test_that("detailed datetime ranges keep the time zone of the data", {
  shanghai <- as.POSIXct("2026-01-01", tz = "Asia/Shanghai") + 0:3
  utc <- as.POSIXct("2026-01-01", tz = "UTC") + 0:3
  out <- codebook(tibble::tibble(a = shanghai, x = 1:4), .detail = TRUE)
  expect_identical(attr(out$datetime_min, "tzone"), "Asia/Shanghai")
  expect_identical(out$datetime_min[1], shanghai[1])
  expect_identical(out$datetime_max[1], shanghai[4])
  expect_identical(
    codebook(
      tibble::tibble(a = as.POSIXlt(shanghai)),
      .detail = TRUE
    )$datetime_min,
    shanghai[1]
  )
  # One column cannot show two time zones.
  mixed <- codebook(tibble::tibble(a = shanghai, b = utc), .detail = TRUE)
  expect_identical(attr(mixed$datetime_min, "tzone"), "UTC")
  expect_equal(
    as.numeric(mixed$datetime_min),
    as.numeric(c(shanghai[1], utc[1]))
  )
  # A wide table uses a separate route.
  wide <- c(
    list(a = shanghai),
    stats::setNames(rep(list(1:4), 256), paste0("x", 1:256))
  )
  wide <- codebook(tibble::as_tibble(wide), .detail = TRUE)
  expect_identical(wide$datetime_min[1], shanghai[1])
  # Without a stored zone, datetimes use the session's zone, as in `summ()`.
  local <- codebook(
    tibble::tibble(a = as.POSIXct("2026-01-01")),
    .detail = TRUE
  )
  expect_identical(attr(local$datetime_min, "tzone"), "")
  none <- codebook(tibble::tibble(a = shanghai[0]), .detail = TRUE)
  expect_identical(attr(none$datetime_min, "tzone"), "Asia/Shanghai")
})
