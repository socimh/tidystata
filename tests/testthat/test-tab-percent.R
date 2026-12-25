test_that("percentage bases and margins use raw counts after flipping", {
  d <- data.frame(a = c("B", "A", "A", "B", "A"), b = c(1, 1, 1, 2, 1))
  cells <- function(x) unname(as.matrix(x[-1]))
  expected <- list(
    row = rbind(c(100, 0, 100), c(50, 50, 100), c(80, 20, 100)),
    column = rbind(c(75, 0, 60), c(25, 100, 40), c(100, 100, 100)),
    cell = rbind(c(60, 0, 60), c(20, 20, 40), c(80, 20, 100))
  )
  for (base in names(expected)) {
    z <- fre2(d, a, b, .pct = base)
    expect_equal(cells(z), expected[[base]])
    expect_identical(z, tab2(d, a, b, .pct = base, .total = TRUE))
    expect_equal(cells(tab2(d, a, b, .pct = base)), expected[[base]][1:2, 1:2])
    expect_type(z[[2]], "double")
  }
  flipped <- fre2(d, a, b, .flip = TRUE, .pct = "row")
  expect_equal(cells(flipped), t(expected$column))
  expect_identical(tab2(d, a, b), tab2(d, a, b, .pct = "none"))
  expect_identical(fre2(d, a, b), fre2(d, a, b, .pct = "none"))
  expect_error(tab2(d, a, b, .pct = "col"), "pct")
  expect_error(fre2(d, a, b, .pct = TRUE), "pct")
  d$.pct <- d$b
  expect_equal(cells(tab2(d, a, .pct, .pct = "row")), expected$row[1:2, 1:2])
})

test_that("weighted bases distinguish empty cells from undefined percentages", {
  d <- data.frame(a = c(1, 1, 2, 3), b = c(1, 2, 3, 3), w = c(1, 3, 0, NA))
  expect_message(z <- fre2(d, a, b, .wt = w, .pct = "row"), "Excluded")
  expect_equal(z[[2]], c(25, 25))
  expect_equal(z[[3]], c(75, 75))
  expect_equal(z$total, c(100, 100))
  d <- d[1:3, ]
  for (base in c("row", "column", "cell")) {
    x <- fre2(d, a, b, .wt = w, .pct = base)
    y <- fre2(d, a, b, .wt = w * 7, .wt_type = "analytic", .pct = base)
    expect_equal(x, y)
    expect_equal(x, fre2(d, a, b, .wt = w * 2, .pct = base))
    zeros <- fre2(d, a, b, .wt = 0, .pct = base)
    expect_equal(nrow(zeros), 0L)
  }
  column <- tab2(d, a, b, .wt = w, .pct = "column")
  expect_equal(column[[2]], 100)
  expect_equal(column[[3]], 100)
})

test_that("pairs, missing keys and displayed missing values have local bases", {
  d <- tibble::tibble(
    g = c(1, 1, NA, NA),
    a = factor(c("x", "x", "x", NA)),
    b = c("", NA, "", ""),
    c = 1:4
  )
  z <- tab2(d, a, b, high = c > 1, .by = g, .missing = TRUE, .pct = "row")
  expect_length(z, 2)
  expect_length(z[[1]], 3)
  expect_equal(z[[1]][[1]][[2]], 50)
  expect_equal(z[[1]][[1]][[3]], 50)
  expect_equal(z[[2]][[1]][[2]], c(100, 100))
  expect_equal(z[[1]][[2]][[2]], 50)
  expect_s3_class(z[[1]][[1]], "tbl_df")
  expect_identical(tab2(d[0, ], a, b, .pct = "row"), tab2(d[0, ], a, b))
  expect_identical(
    tab2(d, dplyr::starts_with("absent"), .pct = "cell"),
    tab2(d, dplyr::starts_with("absent"))
  )
})

test_that("percentages preserve labels, containers and count-based tests", {
  d <- data.frame(a = c(1, 1, 2, 2), b = c(1, 2, 1, 2), w = c(3, 1, 1, 3))
  attr(d$a, "labels") <- c(First = 1, Second = 2)
  expect_message(x <- fre2(d, a, b, .wt = w, .chi2 = TRUE), "Pearson")
  expect_message(
    y <- fre2(d, a, b, .wt = w, .chi2 = TRUE, .pct = "cell"),
    "Pearson"
  )
  expect_identical(attr(x, "chi2"), attr(y, "chi2"))
  expect_equal(attr(y, "chi2")$statistic, 2)
  expect_identical(x[[1]], y[[1]])
  expect_identical(class(y), "data.frame")
  expect_s3_class(tab2(d, a, b, .type = "tibble", .pct = "row"), "tbl_df")
  if (requireNamespace("data.table", quietly = TRUE)) {
    dt <- data.table::as.data.table(d)
    expect_s3_class(tab2(dt, a, b, .pct = "column"), "data.table")
  }
  if (requireNamespace("flextable", quietly = TRUE)) {
    ft <- fre2(d, a, b, .wt = w, .pct = "row", .type = "flextable")
    expect_s3_class(ft, "flextable")
    expect_equal(ft$body$dataset[[2]], c(75, 25, 50))
  }
})
