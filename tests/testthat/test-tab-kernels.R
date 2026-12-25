test_that("weight shortcuts preserve validation and row alignment", {
  d <- data.frame(g = c(1L, 1L, 2L, 2L), x = c(1L, 2L, NA, 1L))
  w <- c(3, 1, 0, 0)
  expect_identical(
    tab(d, x, .by = g, .wt = w),
    tab(d, x, .by = g, .wt = setNames(w, letters[1:4]))
  )
  expect_message(z <- tab(d, x, .wt = c(NA, 2, 0, 1)), "Excluded 1")
  expect_identical(z$n, c(1, 2))
  expect_error(tab(d, x, .wt = c(1, 0, -1, Inf)), "finite")
  expect_error(tab(d, x, .wt = c(1, 0, -1, 2)), "negative")
})

test_that("compact cross tables preserve missing codes, holes and totals", {
  d <- data.frame(
    x = c(1L, 1L, 4L, NA),
    y = c(2L, NA, 2L, 3L),
    w = c(2, 3, 4, 5)
  )
  z <- tab2(.missing = TRUE, d, x, y, .wt = w)
  expect_identical(z[[2]], c(2, 4, 0))
  expect_identical(z[[3]], c(0, 0, 5))
  expect_identical(z[[4]], c(3, 0, 0))
  expect_identical(
    tab2(.missing = TRUE, d, x, y, .total = TRUE)$total,
    c(2L, 1L, 1L, 4L)
  )
})

test_that("integer tables handle missing and extreme codes at every position", {
  top <- .Machine$integer.max
  for (value in c(0L, -5L, top, -top)) {
    for (size in 1:9) {
      for (gap in seq_len(size)) {
        x <- rep(value, size)
        x[gap] <- NA
        out <- tab(data.frame(x = x), x)
        expect_identical(out$x, if (size > 1L) c(value, NA) else NA_integer_)
        expect_identical(out$n, if (size > 1L) c(size - 1L, 1L) else 1L)
      }
    }
  }
  spread <- data.frame(x = c(-top, NA, top, 0L, -top))
  expect_identical(tab(spread, x)$x, c(-top, 0L, top, NA))
  expect_identical(tab(spread, x)$n, c(2L, 1L, 1L, 1L))
})

test_that("the direct route for integer tables matches the general one", {
  for (n in c(300L, 9999L, 10000L, 25000L)) {
    i <- seq_len(n)
    d <- tibble::tibble(
      g = c(3L, NA, -1L, 7L)[i %% 4L + 1L],
      x = c(2L, NA, 5L)[i %% 3L + 1L],
      w = i %% 3
    )
    for (data in list(d, as.data.frame(d))) {
      # Naming `.missing` sends the call through the general route.
      expect_identical(tab(data, x), tab(data, x, .missing = TRUE))
      expect_identical(
        tab(data, x, .by = g),
        tab(data, x, .by = g, .missing = TRUE)
      )
      expect_identical(
        tab(data, x, .by = g, .wt = w),
        tab(data, x, .by = g, .wt = w, .missing = TRUE)
      )
      expect_identical(
        tab1(data, x, w, .by = g),
        tab1(data, x, w, .by = g, .missing = TRUE)
      )
      expect_identical(
        tab1(data, x, g),
        tab1(data, x, g, .missing = TRUE)
      )
    }
  }
})
