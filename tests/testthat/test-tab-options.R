test_that("declared categories expand only within observed group keys", {
  d <- data.frame(
    g = factor(c(1, 2), levels = 1:3),
    a = ordered(c("b", "a"), levels = c("b", "a", "c")),
    b = haven::labelled(c(1, 3), c(One = 1, Two = 2))
  )
  z <- tab(d, a, .by = g, .drop = FALSE)
  expect_identical(z$n, c(1L, 0L, 0L, 0L, 1L, 0L))
  expect_identical(levels(z$a), levels(d$a))
  expect_true(is.ordered(z$a))
  expect_equal(tab1(d, b, .drop = FALSE)$b$n, c(1, 0, 1))
  expect_equal(fre1(d, b, .drop = FALSE)$b$n, c(1, 0, 1, 2))
  expect_equal(fre(d, a, .drop = FALSE)$n, c(1, 1, 0, 2))
  expect_equal(tab(d, a, b, .drop = FALSE)$n, c(1, 0, 0, 0, 0, 1, 0, 0, 0))
  expect_equal(tab2(d, a, b, .drop = FALSE)[[3]], c(0, 0, 0))
  expect_equal(tab(d[0, ], a, .drop = FALSE)$n, rep(0, 3))
  expect_true(all(is.na(fre(d[0, ], a, .drop = FALSE)$percent)))
  expect_identical(tab(d, a), tab(d, a, .drop = TRUE))
  d$a[2] <- NA
  expanded <- tab(d, a, .drop = FALSE, .by = g, .missing = TRUE)
  expect_equal(sum(is.na(expanded$a)), 1)
  expect_equal(expanded$n[is.na(expanded$a)], 1)
  big <- data.frame(a = factor(1, levels = 1:1001))
  big$b <- big$a
  expect_error(tab(big, a, b, .drop = FALSE), "million")
})

test_that("Fisher and Pearson use observed counts before percentages", {
  d <- data.frame(
    a = factor(c(1, 1, 2, 2), levels = 1:3),
    b = c(1, 2, 1, 2),
    w = c(3, 1, 1, 3)
  )
  z <- suppressMessages(fre2(
    d,
    a,
    b,
    .wt = w,
    .pct = "row",
    .drop = FALSE,
    .chi2 = TRUE,
    .fisher = TRUE
  ))
  expect_true(is.na(z[[2]][3]))
  expect_equal(attr(z, "chi2")$statistic, 2)
  exact <- attr(z, "fisher")
  expect_equal(exact$p_value, 34 / 70)
  ref <- stats::fisher.test(matrix(c(3, 1, 1, 3), 2))
  expect_equal(exact$odds_ratio, unname(ref$estimate))
  expect_equal(c(exact$conf_low, exact$conf_high), as.numeric(ref$conf.int))
  expect_error(tab2(d, a, b, .fisher = TRUE, .wt = w / 2), "whole")
  expect_error(
    tab2(d, a, b, .fisher = TRUE, .wt = w, .wt_type = "analytic"),
    "whole"
  )
  expect_error(tab2(d[1:2, ], a, b, .fisher = TRUE), "nonempty")
  expect_null(attr(tab2(d, a, b), "fisher"))
})

test_that("frequency tables include missing responses with eligible weights", {
  d <- tibble::tibble(
    x = c(1, NA, 1, 2),
    y = c(1, 1, NA, NA),
    w = c(2, 3, 0, NA)
  )
  joint <- suppressMessages(tab(d, x, y, .wt = w))
  expect_equal(joint$n, c(2, 3))
  expect_equal(joint$percent, c(40, 60))
  expect_equal(joint$valid, c(100, NA))
  expect_equal(suppressMessages(tab(d, x, y, .wt = w, .missing = FALSE))$n, 2)
  for (fn in list(tab, tab1, tab2, fre, fre1, fre2)) {
    expect_identical(fn(d, x, y), fn(d, x, y, .missing = TRUE))
    expect_false(identical(fn(d, x, y), fn(d, x, y, .missing = FALSE)))
  }
})

test_that("Fisher can include missing responses in a two by two table", {
  d <- tibble::tibble(x = c(1, 1, NA, NA), y = c(1, 2, 1, 2))
  expect_message(
    out <- fre2(d, x, y, .fisher = TRUE),
    "Missing categories are included"
  )
  expect_equal(attr(out, "fisher")$p_value, 1)
})

test_that("zero-count expansion does not invent blank missing categories", {
  d <- data.frame(
    g = c("A", "B"),
    x = factor(c("", "a"), levels = c("", "a", "b"))
  )
  included <- tab(d, x, .by = g, .drop = FALSE)
  expect_equal(included$g[included$x == ""], "A")
  complete <- tab(d, x, .by = g, .drop = FALSE, .missing = FALSE)
  expect_false(any(complete$x == ""))
  expect_equal(complete$n, c(1L, 0L))
})

test_that("stacked mixed tables show ordinary and tagged missing categories", {
  d <- data.frame(
    x = c(5, haven::tagged_na("a"), haven::tagged_na("b"), NA),
    label = letters[1:4]
  )
  out <- tab1(d, x, label, .type = "tibble")
  expect_identical(out$value[out$variable == "x"], c("5", NA, ".a", ".b"))
  expect_equal(out$n[out$variable == "x"], rep(1L, 4))
})

test_that("tagged grouping keys stay in separate ordered blocks", {
  a <- haven::tagged_na("a")
  b <- haven::tagged_na("b")
  d <- data.frame(
    g = c(a, a, b, b, NA, NA),
    x = factor(c("x", NA, "y", NA, "x", NA), levels = c("x", "y", "z"))
  )
  for (drop in c(FALSE, TRUE)) {
    for (desc in c(FALSE, TRUE)) {
      out <- tab(d, x, .by = g, .drop = drop, .desc = desc)
      tags <- haven::na_tag(out$g)
      expect_identical(
        tags,
        rep(c(NA_character_, "a", "b"), each = if (drop) 2L else 4L)
      )
      expect_equal(
        out$cum[seq(
          if (drop) 2L else 4L,
          nrow(out),
          by = if (drop) 2L else 4L
        )],
        rep(100, 3)
      )
    }
  }
})

test_that("empty strings display first and enter missing subtotals", {
  d <- tibble::tibble(x = c("", "a", "b", "", NA))
  for (out in list(fre(d, x), fre1(d, x)$x)) {
    category <- out[[1L]]
    expect_identical(category[1L], "")
    expect_equal(out$cum[1L], 40)
    expect_true(is.na(out$valid[1L]))
    expect_equal(out$n[category %in% "Valid Total"], 2)
    expect_equal(out$n[category %in% "Missing Total"], 3)
  }
})

test_that("grouped cross-tabs distinguish literal NA from missing keys", {
  d <- data.frame(
    g = c("NA", NA, "<missing>", "NA", NA),
    a = c(1, 1, 2, 2, 2),
    b = c(1, 0, 0, 1, 0)
  )
  for (fun in list(tab2, fre2)) {
    out <- fun(d, a, b, .by = g)
    expect_setequal(names(out), c("g = NA", "g = <missing>", "g = <missing>1"))
    expect_identical(out[["g = NA"]], fun(d[d$g %in% "NA", ], a, b))
    expect_identical(out[["g = <missing>1"]], fun(d[is.na(d$g), ], a, b))
  }

  d <- data.frame(
    g = c("a, h = b", "a"),
    h = c("c", "b, h = c"),
    a = 1:2,
    b = 1
  )
  out <- tab2(d, a, b, .by = c(g, h))
  expect_length(out, 2L)
  expect_identical(anyDuplicated(names(out)), 0L)
})

test_that("frequency ordering puts incomplete keys after complete keys", {
  d <- data.frame(
    g = c("", "a", "", "b", NA),
    h = 1L,
    x = 1:5,
    w = c(3, 1, 3, 2, 4)
  )
  for (fun in list(tab, fre)) {
    out <- fun(d, x, .by = g, .group_order = "frequency")
    expect_identical(unique(out$g), c("a", "b", "", NA))
    out <- fun(d, x, .by = c(h, g), .wt = w, .group_order = "frequency")
    expect_identical(unique(out$g), c("b", "a", "", NA))
  }
  d$g <- factor(d$g)
  out <- tab(d, x, .by = g, .group_order = "frequency")
  expect_identical(as.character(unique(out$g)), c("a", "b", "", NA))
})

test_that("frequency ordering breaks ties among tagged and NaN keys by key order", {
  d <- data.frame(g = c(haven::tagged_na("b"), haven::tagged_na("a")), x = 1:2)
  keys <- tab(d, x, .by = g)
  out <- tab(d, x, .by = g, .group_order = "frequency")
  expect_identical(haven::na_tag(out$g), haven::na_tag(keys$g))
  expect_identical(haven::na_tag(out$g), c("a", "b"))
  nan <- data.frame(g = c(NaN, NA), x = 1:2)
  keys <- tab(nan, x, .by = g)
  out <- tab(nan, x, .by = g, .group_order = "frequency")
  expect_identical(is.nan(out$g), is.nan(keys$g))
})

test_that("frequency and cross-tables write ordinary magnitudes in full", {
  d <- tibble::tibble(
    x = c(1e-4, 50000, 100000, -2e6, 1e200),
    g = c(1, 1, 2, 2, 2)
  )
  text <- c("-2000000", "0.0001", "50000", "100000", "1e+200")
  expect_identical(fre(d, x)$x, c(text, "Total"))
  expect_identical(fre1(d, x)$x$value, c(text, "Total"))
  expect_named(tab2(d, g, x)[-1], text)
  expect_identical(fre2(d, x, g)[[1]], c(text, "total"))
})

test_that("cross-tables separate decimals that share fifteen digits", {
  d <- tibble::tibble(k = 1:3, x = c(0.3, 0.1 + 0.2, 0.5))
  out <- tab2(d, k, x)
  expect_named(out, c("k \\ x", "0.3", "0.30000000000000004", "0.5"))
  expect_identical(unname(as.matrix(out[-1])), diag(1L, 3L))
  expect_identical(names(fre2(d, k, x))[2:4], names(out)[-1])
  d$x <- haven::labelled(d$x, c(Third = 0.3))
  expect_named(tab2(d, k, x), names(out))
})
