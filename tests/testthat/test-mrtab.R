test_that("multiple selections use two different bases", {
  d <- data.frame(q1 = c(1, 1, 0), q2 = c(TRUE, FALSE, TRUE), q3 = 0)
  attr(d$q1, "label") <- "Bus"
  z <- mrtab(d, q1:q3)
  expect_equal(z$n, c(2, 2, 0))
  expect_equal(z$respondents, rep(3, 3))
  expect_equal(z$responses, rep(4, 3))
  expect_equal(z$respondent_pct, c(2, 2, 0) / 3 * 100)
  expect_equal(z$response_pct, c(50, 50, 0))
  expect_equal(z$label[1], "Bus")
  expect_error(mrtab(d, bad = q1 + 1), "bad")
  expect_error(mrtab(d, bad = factor(q1)), "bad")
})

test_that("respondent eligibility precedes analytic normalization", {
  d <- tibble::tibble(
    g = c(1, 1, 1, NA, NA),
    q1 = haven::labelled_spss(c(1, 0, 9, 0, NA), na_values = 9),
    q2 = c(NA, 0, NA, 0, NA),
    w = c(3, 1, 5, 1, 1)
  )
  z <- mrtab(d, q1:q2, .by = g, .wt = w, .include = TRUE)
  expect_equal(z$respondents, c(4, 4, 1, 1))
  expect_equal(z$n, c(3, 0, 0, 0))
  expect_equal(z$miss_n, c(0, 1, 0, 0))
  expect_equal(z$response_pct, c(100, 0, NA, NA))
  expect_identical(
    z,
    mrtab(dplyr::group_by(d, g), q1:q2, .wt = w, .include = TRUE)
  )
  a <- mrtab(d, q1:q2, .by = g, .wt = w, .include = TRUE, .wt_type = "analytic")
  expect_equal(a$n, c(1.5, 0, 0, 0))
  expect_equal(a$respondent_pct, z$respondent_pct)
  expect_true(all(is.na(mrtab(d[3, ], q1:q2)$respondent_pct)))
  expect_equal(nrow(mrtab(d[0, ], q1:q2, .by = g)), 0)
  expect_error(mrtab(d, q1, .wt = -w), "negative")
})

test_that("grouping columns cannot reuse result column names", {
  expect_error(
    mrtab(data.frame(n = 1:2, q = c(1, 0)), q, .by = n),
    "clashes with a result column"
  )
})
