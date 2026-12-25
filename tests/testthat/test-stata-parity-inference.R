# Independent StataNow 19.5 results from inference.do and boundaries.do.
# Check every cell, including the missingness mask and significance decisions.
expect_stata_cells <- function(actual, expected, probability = FALSE) {
  expect_identical(unname(is.na(actual)), unname(is.na(expected)))
  ok <- !is.na(expected)
  bad <- which(
    abs(actual[ok] - expected[ok]) > 1e-12 * pmax(1, abs(expected[ok]))
  )
  expect_length(bad, 0L)
  if (probability) {
    expect_equal(actual[ok] < 0.05, expected[ok] < 0.05)
  }
}

test_that("sparse pairs match Stata, including held-out sample sizes", {
  b <- stata_fixture("binary")
  expect_equal(nrow(b), 389L)
  expect_false(anyDuplicated(b[1:4]) > 0)
  samples <- lapply(seq_len(nrow(b)), function(j) {
    i <- seq_len(b$n[j])
    x <- i <= b$a[j]
    y <- i <= b$k[j] | (i > b$a[j] & i <= b$a[j] + b$b[j] - b$k[j])
    data.frame(pair = j, x = as.numeric(x), y = as.numeric(y))
  })
  data <- do.call(rbind, samples)
  out <- suppressWarnings(spearman(data, x, y, .by = pair))
  expect_equal(out$pair, seq_len(nrow(b)))
  expect_equal(out$n, b$n)
  expect_stata_cells(out$r, b$rho)
  expect_stata_cells(out$p, b$prob, TRUE)
})

test_that("a singleton against balanced binary ranks has exact two-sided p = 1", {
  x <- as.numeric(1:20 <= 10)
  y <- as.numeric(1:20 == 1)
  permutations <- abs(stats::cor(x, diag(20), method = "spearman"))
  expect_equal(as.numeric(permutations), rep(1 / sqrt(19), 20))
  d <- data.frame(x, y)
  expect_warning(a <- spearman(d, x, y), "unreliable")
  expect_warning(b <- pwcorr(d, x, y, .method = "spearman"), "unreliable")
  expect_identical(a, b)
  expect_equal(a$p, mean(permutations >= abs(a$r) - 1e-14))
  expect_identical(a$p, 1)
})

test_that("tabstat and correlation estimates match Stata over 36 designs", {
  ref <- stata_fixture("inference")
  expect_equal(nrow(ref), 108L)
  d <- do.call(
    rbind,
    lapply(1:36, function(id) {
      i <- seq_len(if (id <= 30) id + 2 else 23)
      x <- (i^2 + 5 * i + id) %% 19 - 7
      if (id > 30) {
        x <- x + 10^(id - 21)
      }
      data.frame(
        id,
        x,
        y = (7 * i + floor(i / 3)) %% 11 - 5,
        f = 1 + i %% 4,
        a = (1 + i %% 5) / 10
      )
    })
  )
  stats <- names(ref)[3:13]
  for (wt in c("none", "fw", "aw")) {
    expected <- ref[ref$wt == wt, ]
    weight <- switch(wt, none = NULL, fw = d$f, aw = d$a)
    type <- if (wt == "aw") "analytic" else "frequency"
    s <- tabstat(d, x, .by = id, .wt = !!weight, .wt_type = type, .stat = stats)
    expect_equal(s$id, expected$id)
    expect_equal(s$n, expected$n, tolerance = 0)
    for (stat in stats[-1]) {
      expect_stata_cells(s[[stat]], expected[[stat]])
    }
    r <- pwcorr(d, x, y, .by = id, .wt = !!weight, .wt_type = type)
    expect_equal(r$id, expected$id)
    expect_stata_cells(r$r, expected$r)
    expect_stata_cells(r$p, expected$p, TRUE)
  }
  rank <- spearman(d, x, y, .by = id)
  expect_stata_cells(rank$r, ref$rho[ref$wt == "none"])
  expect_stata_cells(rank$p, ref$prob[ref$wt == "none"], TRUE)
})

boundary <- stata_fixture("boundaries")
boundary <- stats::setNames(boundary$value, boundary$test)

test_that("Stata sample rules match for zero weights and degenerate inputs", {
  d <- data.frame(
    x = c(1, 2, 4, 9),
    y = c(4, 1, 3, 8),
    w = c(1, 1, 1, 0),
    g = c(1, 1, NA, NA),
    constant = 2
  )
  stats <- c("n", "sd", "se")
  for (fn in list(summ, tabstat)) {
    out <- fn(d, x, .wt = w, .wt_type = "analytic", .stat = stats)
    expect_stata_cells(
      unname(unlist(out[stats])),
      unname(boundary[paste0("zero_", stats)])
    )
    expect_equal(fn(d, x, .stat = "mad")$mad, boundary[["mad"]])
    expect_equal(
      fn(d, x, .stat = "mad", .wt = 1:4, .wt_type = "analytic")$mad,
      boundary[["weighted_mad"]]
    )
    expect_warning(
      empty <- fn(rep(NA_real_, 4), .stat = "sum"),
      "entirely missing"
    )
    expect_equal(empty$sum, boundary[["empty_sum"]])
    expect_error(fn(d, x, .wt = 1.25), "whole")
  }
  expect_equal(
    tabstat(d, x, .by = g, .stat = "n", .missing = FALSE)$n,
    boundary[["by_n"]]
  )
  expect_equal(
    tab(d, x, .wt = w, .wt_type = "analytic")$n,
    rep(boundary[["zero_count"]], 3)
  )
  expect_equal(tab(d, x, .wt = w)$x, d$x[1:3])
  r <- pwcorr(d, x, y, .wt = w, .wt_type = "analytic")
  expect_equal(r$n, boundary[["zero_n"]])
  expect_stata_cells(r$p, boundary[["zero_p"]], TRUE)
  expect_warning(s <- spearman(d, x, constant), "unreliable")
  expect_equal(s$r, boundary[["constant"]])
  expect_stata_cells(s$p, boundary[["constant_p"]], TRUE)
  expect_warning(a <- spearman(d[1:2, ], x, y), "two observations")
  expect_warning(b <- pwcorr(d[1:2, ], x, y), "two observations")
  expect_stata_cells(a$p, boundary[["spearman_two"]], TRUE)
  expect_stata_cells(b$p, boundary[["pearson_two"]], TRUE)
})

test_that("weighted cutoffs and neighboring probabilities match Stata", {
  x <- c(1, 2, 4, 9)
  expect_equal(summ(x, .stat = "p50.000001")$p50.000001, boundary[["plain_p"]])
  expect_error(xtile(x, 6), "observation count")
  expect_warning(partial <- xtile(c(1, 2, 4, NA), 5, FALSE), "Tied")
  expect_equal(partial[3], boundary[["partial_bin"]])
  expect_warning(z <- xtile(rep(2, 4), 2, labels = FALSE), "Tied")
  expect_equal(z, rep(boundary[["constant_bin"]], 4))
  expect_equal(
    xtile(x, 2, FALSE, wt = c(1, 1, 1, 0))[4],
    boundary[["zero_bin"]]
  )
  delta <- c(-1e-6, -2e-7, 0, 2e-7, 1e-6)
  for (i in seq_along(delta)) {
    w <- c(1, 1, 1, 1 + delta[i])
    stats <- c("p25", "median", "p75")
    out <- summ(x, .wt = w, .wt_type = "analytic", .stat = stats)
    expect_equal(
      unname(unlist(out[stats])),
      unname(boundary[paste0("pct", i, "_", 1:3)])
    )
    expect_equal(xtile(x, 2, FALSE, wt = w)[3], boundary[[paste0("bin", i)]])
  }
})

test_that("tables and key identity reproduce Stata missing categories", {
  d <- data.frame(
    x = c(1, 1, 2, NA, haven::tagged_na("a"), haven::tagged_na("b")),
    y = c(1, 2, 1, 2, 1, 1),
    s = c("a", "b", "", "a", "", "b")
  )
  a <- attr(tab2(d, x, y, .chi2 = TRUE), "chi2")
  b <- attr(tab2(d, x, y, .chi2 = TRUE, .missing = FALSE), "chi2")
  expect_stata_cells(a$statistic, boundary[["tag_chi"]])
  expect_stata_cells(a$cramers_v, boundary[["tag_v"]])
  expect_stata_cells(b$statistic, boundary[["complete_chi"]])
  expect_equal(
    haven::na_tag(utils::tail(tab(d, x, .missing = TRUE)$x, 2)),
    c("a", "b")
  )
  expect_true(all(c(".a", ".b") %in% names(tab2(d, y, x, .missing = TRUE))))
  expect_equal(duplicates_tag(d, x)$dup[5], boundary[["duplicate"]])
  expect_invisible(isid(d[3:6, ], x, .missing = TRUE))
  expect_equal(sum(tab(d, s, .missing = FALSE)$n), boundary[["string_n"]])
  expect_equal(misstable(d, s)$miss_n, boundary[["empty_string"]])
  expect_equal(as_dummy(d, s, .names = "index")$s_1[3], boundary[["dummy"]])
  m <- data.frame(x = c(0, 1, 1, rep(NA, 6)), y = c(0, 1, 0, rep(1, 6)))
  complete <- tab2(m, x, y, .chi2 = TRUE, .exact = TRUE, .missing = FALSE)
  expect_message(
    inclusive <- tab2(m, x, y, .chi2 = TRUE),
    "Missing categories are included"
  )
  expect_equal(attr(complete, "chi2")$n, 3)
  expect_equal(attr(inclusive, "chi2")$n, 9)
  expect_error(tab2(m, x, y, .exact = TRUE), "missing = FALSE")
  expect_message(fre2(m, x, y, .chi2 = TRUE), "Missing categories are included")
  expect_stata_cells(
    attr(complete, "chi2")$p_value,
    boundary[["default_p"]],
    TRUE
  )
  expect_stata_cells(
    attr(complete, "exact")$p_value,
    boundary[["fisher"]],
    TRUE
  )
  expect_stata_cells(
    attr(inclusive, "chi2")$p_value,
    boundary[["inclusive_p"]],
    TRUE
  )
  items <- data.frame(a = c(1, 1, 0, 0, NA), b = c(1, 0, 0, NA, NA))
  expect_equal(mrtab(items)$respondents[1], boundary[["respondents"]])
  expect_equal(mrtab(items)$n[1], boundary[["responses"]])
  expect_equal(
    mrtab(items, .include = TRUE)$respondents[1],
    boundary[["included"]]
  )
})

test_that("expanded tables retain the ordinary and tagged Stata categories", {
  ref <- stata_fixture("review-050")
  expected <- stats::setNames(ref$value, ref$metric)
  a <- haven::tagged_na("a")
  b <- haven::tagged_na("b")
  d <- tibble::tibble(
    x = haven::labelled(
      c(1, 2, a, b, NA, a),
      c(One = 1, Two = 2, Unused = 3)
    ),
    y = c(1L, 1L, 2L, 1L, 2L, 2L),
    g = c(a, a, a, b, b, NA)
  )
  keys <- c(NA_character_, "a", "b")
  n <- unname(expected[c("tags_dot", "tags_a", "tags_b")])
  for (legacy in list(NULL, TRUE)) {
    withr::local_options(list(dplyr.legacy_locale = legacy))
    ordinary <- suppressWarnings(tab(d, x))
    expanded <- suppressWarnings(tab(d, x, .drop = FALSE))
    expect_identical(haven::na_tag(expanded$x[is.na(expanded$x)]), keys)
    expect_equal(expanded$n[is.na(expanded$x)], n)
    expect_equal(expanded$n[expanded$x %in% 3], 0L)
    expect_equal(expanded$n[!expanded$x %in% 3], ordinary$n)
    expect_equal(expanded$percent[!expanded$x %in% 3], ordinary$percent)
    expect_equal(sum(expanded$n), expected[["tags_total"]])
    totals <- suppressWarnings(fre(d, x, .drop = FALSE))
    expect_equal(totals$n[totals$x %in% "Total"], expected[["tags_total"]])
    wide <- suppressWarnings(tab2(d, y, x, .drop = FALSE))
    expect_equal(
      colSums(wide[c("NA", ".a", ".b")]),
      stats::setNames(n, c("NA", ".a", ".b"))
    )
    grouped <- suppressWarnings(tab(d, x, .by = g, .drop = FALSE))
    expect_equal(sum(grouped$n), expected[["tags_total"]])
    category <- haven::na_tag(grouped$g)
    expect_equal(
      vapply(
        keys,
        function(key) sum(grouped$n[category %in% key]),
        numeric(1),
        USE.NAMES = FALSE
      ),
      c(1, 3, 2)
    )
  }
})

test_that("blank strings retain Stata order across grouping key types", {
  ref <- stata_fixture("review-050")
  expected <- stats::setNames(ref$value, ref$metric)
  d <- tibble::tibble(x = c("", "a", "b", ""), g = 1L)
  for (key in list(
    1L,
    1,
    as.Date("2020-01-01"),
    haven::labelled(1, c(A = 1))
  )) {
    d$g <- rep(key, nrow(d))
    for (fn in list(tab, fre)) {
      out <- fn(d, x, .by = g)
      expect_identical(out$x[1:3], c("", "a", "b"))
      expect_equal(out$n[1], expected[["blank_count"]])
      expect_stata_equal(out$cum[1], expected[["blank_cum"]])
      expect_equal(out$cum[1:3], c(50, 75, 100))
    }
  }
})

test_that("Pearson rounding agrees in both formats and across grouping paths", {
  ref <- stata_fixture("review-050")
  x <- c(0.1, 0.7, 1.3)
  d <- data.frame(
    x = c(x, NA),
    y = c(3 * x + c(1e-9, -2e-9, 1e-9), 1),
    g = 1L
  )
  expected <- corr(d, x, y, .by = g)$r
  expect_stata_equal(expected, ref$value[ref$metric == "pearson_r"])
  expect_identical(corr(d, x, y)$r, expected)
  expect_identical(corr(d, x, y, .wide = TRUE)$x[2L], expected)
  expect_identical(corr(d, x, y, .by = g, .wide = TRUE)$x[2L], expected)
  expect_identical(pwcorr(d, x, y, .wide = TRUE)$x[2L], expected)
  expect_identical(pwcorr(d, x, y, .listwise = TRUE)$r, expected)
})

test_that("normalizing NaN reproduces Stata inference on ordinary missings", {
  ref <- stata_fixture("review-050")
  expected <- stats::setNames(ref$value, ref$metric)
  d <- data.frame(
    x = c(1, 1, 2, 2, rep(NA_real_, 4), rep(NaN, 4)),
    y = c(0, 1, 0, 1, rep(0, 4), rep(1, 4))
  )
  run <- function(data) {
    suppressMessages(attr(tab2(data, y, x, .chi2 = TRUE), "chi2"))
  }
  expect_lt(run(d)$p_value, 0.05)
  d$x[is.nan(d$x)] <- NA_real_
  out <- run(d)
  expect_equal(out$n, expected[["ordinary_missing_n"]])
  expect_stata_cells(out$p_value, expected[["ordinary_missing_p"]], TRUE)
})
