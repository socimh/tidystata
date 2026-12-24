test_that("explicit panel identifiers reproduce grouped shifts and differences", {
  d <- data.frame(
    id = rep(1:2, each = 4),
    t = rep(c(1L, 2L, 4L, 5L), 2),
    x = c(1, 3, 6, 10, 11, 15, NA, 21)
  )
  for (i in list(1:8, c(6, 2, 7, 1, 8, 3, 5, 4))) {
    z <- d[i, ]
    for (fun in list(stata_lag, stata_lead, stata_diff)) {
      for (k in 0:2) {
        ref <- dplyr::mutate(z, value = fun(x, k, t), .by = id)
        expect_identical(fun(z$x, k, z$t, id = z$id), ref$value)
      }
    }
  }
  id <- factor(c("a", NA, "a", NA))
  t <- as.Date("2020-01-01") + c(0, 0, 1, 1)
  x <- haven::labelled(1:4, c(first = 1L))
  expect_identical(
    stata_lag(x, time = t, id = id),
    vctrs::vec_slice(x, c(NA, NA, 1L, 2L))
  )
  expect_identical(
    stata_diff(t, time = c(1, 1, 2, 2), id = id),
    as.difftime(c(NA, NA, 1, 1), units = "days")
  )
  expect_identical(
    stata_lead(1:4, time = c(1, NA, 2, 2), id = id),
    c(3L, NA, NA, NA)
  )
  expect_error(stata_diff(1:4, time = c(1, 1, 1, 2), id = id), "Repeated time")
  expect_error(stata_lag(1:3, time = 1:3, id = 1:2), "same length")
  expect_error(stata_lead(1:3, time = 1:3, id = list(1, 2, 3)), "atomic")
  expect_identical(
    stata_diff(integer(), time = integer(), id = integer()),
    numeric()
  )
})

test_that("whole panel differences preserve gaps and fractional time matches", {
  x <- c(3, 4, 9, 7, 4, 5)
  id <- rep(1:2, each = 3)
  expect_identical(
    stata_diff(x, time = c(1L, 2L, 4L, 1L, 2L, 3L), id = id),
    c(NA, 1, NA, NA, -3, 1)
  )
  expect_identical(
    stata_diff(x, time = c(1, 1.5, 2, 1, 1.5, 2), id = id),
    c(NA, NA, 6, NA, NA, -2)
  )
})

test_that("interleaved integer panels preserve gaps and original positions", {
  id <- rep(-9999:10000, 5L)
  t <- rep(c(-3L, -2L, 0L, 1L, 2L), each = 20000)
  x <- as.double(seq_along(t))
  for (shift in c(-2L, -1L, 0L, 1L, 2L)) {
    ref <- x[match(id * 10L + t - shift, id * 10L + t)]
    actual <- if (shift < 0) {
      stata_lead(x, -shift, time = t, id = id)
    } else {
      stata_lag(x, shift, time = t, id = id)
    }
    expect_identical(actual, ref)
  }
  expect_identical(
    stata_diff(x, time = t, id = id),
    x - stata_lag(x, time = t, id = id)
  )
  t[20001] <- t[1]
  expect_error(stata_lag(x, time = t, id = id), "Repeated|repeated|once")
})
