test_that("repeated conversions preserve bad rows, special values and formatting", {
  x <- c("$1,234", "invalid", "1e-8", "NaN", NA, "-0", ".", "bad")
  text <- rep(x, 1250L)
  expect_warning(y <- destring(text), "not numbers")
  expected <- rep(c(1234, NA, 1e-8, NaN, NA, -0, NA, NA), 1250L)
  expect_identical(as.vector(y), expected)
  expect_identical(1 / as.vector(y), 1 / expected)
  bad <- which(text %in% c("invalid", "bad"))
  expect_identical(attr(y, "problems")$row, bad)
  expect_identical(attr(y, "problems")$actual, text[bad])
  expect_identical(
    destring(rep(c("1 kg", "2 kg"), 5000), ignore = " kg"),
    rep(c(1, 2), 5000)
  )
  plain <- paste0("-", seq_len(10000), "e-2")
  expect_identical(destring(plain), as.numeric(plain))
  z <- c(1e-8, 1e12, Inf, NA, NaN, 0, -0, -1.5)
  expect_identical(tostring(rep(z, 1250L)), rep(tostring(z), 1250L))
  late <- c(rep("1", 262144L), "bad")
  expect_warning(parsed <- destring(late), "not a number|not numbers")
  expect_identical(attr(parsed, "problems")$row, 262145L)
  expect_identical(tostring(c(rep(2, 262144L), 3))[262145L], "3")
})

test_that("wide profile columns retain the narrow profile schema and values", {
  a <- data.frame(
    value = c(2L, -1L, 3L, NA_integer_),
    score = c(Inf, 4, -Inf, NA),
    flag = c(FALSE, NA, TRUE, TRUE),
    text = c("y", "a", NA, ""),
    missing = rep(NA_integer_, 4)
  )
  data <- a[rep(seq_along(a), 52L)]
  z <- codebook(data, .detail = TRUE)
  expected <- codebook(a, .detail = TRUE)
  expect_identical(z[seq_along(a), ], expected)
  expect_identical(z$top, rep(expected$top, 52L))
  expect_identical(z$sd, rep(expected$sd, 52L))
  expect_identical(
    codebook(data[0L, ], .detail = TRUE)[seq_along(a), ],
    codebook(a[0L, ], .detail = TRUE)
  )
})

test_that("deciles use the first cumulative weight in the tolerance band", {
  x <- seq_len(2000L)
  w <- c(1, rep(1e-12, 1998L), 1)
  expect_identical(xtile(x, 2, wt = w, labels = FALSE), c(1L, rep(2L, 1999L)))
  expect_identical(xtile(x, 10, labels = FALSE), rep(1:10, each = 200))
  expect_identical(
    xtile(x, 10, wt = rep(1, 2000), labels = FALSE),
    xtile(x, 10, labels = FALSE)
  )
})
