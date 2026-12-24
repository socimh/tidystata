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
