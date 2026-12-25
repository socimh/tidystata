test_that("common Pearson samples retain pairwise arithmetic and counts", {
  d <- data.frame(
    a = c(1e16, 1e16 + 2, 1e16 + 4, NA, 0),
    b = c(4, 2, 5, 3, NaN),
    c = c(8, 3, 1, 0, 1),
    constant = 1
  )
  for (rows in list(1:5, 1L, integer(), 4:5)) {
    x <- d[rows, ]
    expected <- pwcorr(x[stats::complete.cases(x), ], .adjust = "sidak")
    expect_identical(pwcorr(x, .listwise = TRUE, .adjust = "sidak"), expected)
    expected$p <- NULL
    expect_identical(corr(x), expected)
  }
})

test_that("listwise correlations keep pair order and exact centers across threads", {
  old <- options(tidystata.threads = 1L)
  on.exit(options(old))
  i <- seq_len(120000L)
  d <- data.frame(x = i %% 7L, y = i %% 5L, z = i %% 11L)
  d$x[i %% 17L == 0L] <- NA_integer_
  for (data in list(d, transform(d, w = 1e16 + i * 2))) {
    options(tidystata.threads = 1L)
    expected <- corr(data)
    options(tidystata.threads = 2L)
    expect_identical(corr(data), expected)
    expect_identical(corr(data), expected)
  }
})

test_that("invalid thread settings fall back to one with a single warning", {
  i <- seq_len(100000L)
  d <- data.frame(x = i %% 7L, y = i %% 11L)
  withr::local_options(list(tidystata.threads = 1L))
  expected <- corr(d)
  options(tidystata.threads = 7L)
  expect_warning(actual <- corr(d), "tidystata.threads must be a whole number")
  expect_identical(actual, expected)
  expect_no_warning(actual <- corr(d))
  expect_identical(actual, expected)
})

test_that("ungrouped Pearson results match grouped results for complete rows", {
  d <- data.frame(x = 1:12, y = rep(c(1L, 2L, NA), 4), z = rep(c(-2L, 4L), 6))
  a <- corr(d)
  b <- corr(transform(d, group = 1L), .by = group)
  b$group <- NULL
  expect_identical(a, b)
  expect_identical(a, corr(d, x, y, z))
  expect_identical(a, corr(transform(d, x = as.double(x))))
  expect_identical(a$n, rep(8L, 3))
})
