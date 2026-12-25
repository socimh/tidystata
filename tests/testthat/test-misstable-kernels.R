test_that("packed missing patterns retain the first and last bits and ties", {
  for (width in c(4L, 8L, 16L, 32L, 33L)) {
    d <- as.data.frame(matrix(1L, 5, width))
    d[[1]][1] <- NA_integer_
    d[[width]][2] <- NA_integer_
    d[3, ] <- NA_integer_
    result <- misstable(d, .patterns = TRUE, .all = TRUE)
    expect_identical(result$n, c(2L, 1L, 1L, 1L))
    expect_identical(result[[1L]], c(1L, 1L, 0L, 0L))
    expect_identical(result[[width]], c(1L, 0L, 1L, 0L))
    expect_identical(result$percent, c(40, 20, 20, 20))
  }
  expect_null(missing_pattern_counts(list(c(FALSE, NA)), 1:2))
  expect_error(missing_pattern_counts(list(TRUE), 2L), "index")
})

test_that("missing counts stack in key order and preserve missing groups", {
  d <- data.frame(
    g = factor(c("a", NA, "b", "a"), levels = c("b", "unused", "a")),
    x = c(NA, NA, 1, 1),
    y = c(NA, 1, NA, NA)
  )
  z <- misstable(d, x, y, .by = g)
  expect_identical(z$g, d$g[c(3, 3, 1, 1, 2, 2)])
  expect_identical(z$variable, rep(c("x", "y"), 3))
  expect_identical(z$miss_n, c(0L, 1L, 1L, 2L, 1L, 0L))
  expect_identical(z$miss_pct, c(0, 100, 50, 100, 100, 0))
  expect_identical(misstable(d[0, ], .by = g, .all = TRUE), z[0, ])
  expect_identical(misstable(d[0, ], x, .all = TRUE)$miss_pct, NA_real_)
})

test_that("integer missing counts preserve sorted keys, holes and SPSS masks", {
  d <- data.frame(g = c(1L, NA, -1L, 1L, -1L), x = c(NA, 0, 1, NaN, 1))
  d$y <- haven::labelled_spss(c(1, 99, 2, NA, 99), na_values = 99)
  z <- misstable(d, .by = g)
  expect_identical(z$g, rep(c(-1L, 1L, NA), each = 2))
  expect_identical(z$miss_n, c(0L, 1L, 2L, 1L, 0L, 1L))
  expect_identical(z$n, c(2L, 1L, 0L, 1L, 1L, 0L))
  expect_identical(z$miss_pct, c(0, 50, 100, 50, 0, 100))
})

test_that("numeric missingness scans preserve keys, ties and NA semantics", {
  d <- data.frame(
    g = rep(c(1L, NA, -1L, 1L), 2500),
    x = rep(c(1L, NA, 1L, NA), 2500),
    y = rep(c(NaN, 0, 1, NA), 2500)
  )
  z <- misstable(d, x, y, .by = g, .all = TRUE)
  d$g <- as.double(d$g)
  ref <- misstable(d, x, y, .by = g, .all = TRUE)
  ref$g <- as.integer(ref$g)
  expect_identical(z, ref)
  z <- misstable(d, x, y, .patterns = TRUE, .all = TRUE)
  expect_identical(z$x, c(1L, 1L, 0L, 0L))
  expect_identical(z$y, c(1L, 0L, 1L, 0L))
  expect_identical(z$n, rep(2500L, 4))
})

test_that("missingness selections preserve range order and grouped keys", {
  d <- data.frame(
    g = rep(1:4, 2500),
    a = rep(c(1L, NA_integer_), 5000),
    b = rep(c(NA, 1, NaN, 2), 2500)
  )
  expect_identical(
    misstable(d, b:a, .by = g, .all = TRUE),
    misstable(d, b, a, .by = g, .all = TRUE)
  )
  expect_identical(
    misstable(d, g:b, .by = g, .all = TRUE),
    misstable(d, a, b, .by = g, .all = TRUE)
  )
  expect_identical(
    misstable(d, .patterns = TRUE, .all = TRUE),
    misstable(d, g, a, b, .patterns = TRUE, .all = TRUE)
  )
})

test_that("bare names and ranges match the ordinary selection path", {
  d <- data.frame(
    g = c(1L, 1L, NA, 2L, 2L),
    a = c(NA, 1L, 2L, NA, NA),
    b = c("x", NA, "", "y", NA),
    c = c(1, NaN, 3, 4, NA)
  )
  for (data in list(d, tibble::as_tibble(d))) {
    # `all_of()` and `c()` are evaluated by tidyselect.
    expect_identical(
      misstable(data, a, c, .by = g),
      misstable(data, tidyselect::all_of(c("a", "c")), .by = c("g"))
    )
    expect_identical(
      misstable(data, c:a, .by = g, .all = TRUE),
      misstable(
        data,
        tidyselect::all_of(c("c", "b", "a")),
        .by = "g",
        .all = TRUE
      )
    )
    expect_identical(
      misstable(data, g:b, .by = g),
      misstable(data, tidyselect::all_of(c("g", "a", "b")), .by = "g")
    )
    expect_identical(
      misstable(dplyr::group_by(data, g), a, b, .patterns = TRUE),
      # `group_by()` turns a data frame into a tibble.
      misstable(
        tibble::as_tibble(data),
        tidyselect::all_of(c("a", "b")),
        .by = "g",
        .patterns = TRUE
      )
    )
  }
})

test_that("missing-value tables keep attributes of a tibble input", {
  d <- tibble::tibble(g = c(1L, 2L, 2L), a = c(NA, 1L, NA))
  attr(d, "source") <- "wave 1"
  out <- misstable(d, a, .by = g)
  expect_identical(attr(out, "source"), "wave 1")
  # Positive counts mark custom row names, which tibbles print as `*`.
  expect_lt(.row_names_info(out), 0L)
  expect_identical(out$miss_n, c(1L, 1L))
})
