# Fixed StataNow 19.5 outputs from data-raw/stata-validation/edges.do.
test_that("tags remain distinct across counts, panels and joins", {
  ref <- stata_fixture("random-tags")
  a <- haven::tagged_na("a")
  b <- haven::tagged_na("b")
  d <- data.frame(
    k = rep(c(NA, a, b), 2),
    j = c(a, b, b, NA, a, NA),
    t = rep(1:2, each = 3),
    x = c(2, 5, 7, 8, 4, 9),
    word = c("", " ", "A", "a", "", "bb")
  )
  expect_equal(row_miss(d["word"]), ref$nmiss)
  expect_equal(row_non_miss(d["word"]), 1 - ref$nmiss)
  expect_equal(codebook(d, word)$miss_n, sum(ref$nmiss))
  expect_equal(codebook(d, word, .detail = TRUE)$n, sum(!ref$nmiss))
  expect_equal(row_unique(d$k, d$j), ref$distincts)
  expect_equal(row_nvals(d$k, d$j, .missing = TRUE), ref$distincts)
  expect_equal(row_nvals(d$k, d$j), ref$valid)
  expect_equal(stata_lag(d$x, time = d$t, id = d$k), ref$lag)
  groups <- data.frame(id = d$k[1:3], amount = d$x[1:3])
  out <- stata_merge(d, groups, "m:1", by = c(k = "id"), report = FALSE)
  expect_equal(out$amount, ref$amount)
  expect_identical(haven::na_tag(out$k), haven::na_tag(d$k))
  rev <- stata_merge(groups, d, "1:m", by = c(id = "k"), report = FALSE)
  expect_equal(rev$amount[match(d$x, rev$x)], ref$amount)
})

test_that("Spearman recurrences store each partial sum at double precision", {
  ref <- stata_fixture("random-ranks")
  for (i in seq_len(nrow(ref))) {
    n <- ref$n[i]
    x <- seq_len(n)
    z <- spearman(data.frame(x, y = (x * 37) %% n), x, y)
    expect_lt(abs(z$r - ref$rho[i]), 1e-12)
    expect_lt(abs(z$p - ref$p[i]), 1e-12)
  }
})

test_that("small samples agree on sums, percentiles and empty statistics", {
  ref <- stata_fixture("random-small")
  for (i in seq_len(nrow(ref))) {
    x <- seq_len(ref$n[i])
    out <- summ(
      x,
      .stat = c(
        "n",
        "sum",
        "mean",
        "sd",
        "p25",
        "median",
        "p75",
        "skew",
        "kurtosis"
      )
    )
    expect_stata_equal(as.numeric(unlist(out[-1])), as.numeric(ref[i, ]))
  }
})

test_that("seeded permutation, replication, coding and scale checks", {
  withr::local_seed(81204)
  x <- sample(c(1:8, NA), 60, replace = TRUE)
  d <- data.frame(x, w = sample(1:5, 60, replace = TRUE), g = 1:3)
  expect_equal(tab(d, x, .by = g), tab(d[sample(60), ], x, .by = g))
  expect_equal(summ(d, x, .wt = w)$mean, summ(rep(x, d$w))$mean)
  expect_equal(
    summ(d, x, .wt = w, .wt_type = "analytic"),
    summ(d, x, .wt = 3 * w, .wt_type = "analytic")
  )
  expect_equal(decode(encode(as.character(x))), as.character(x))
})

test_that("collinear triples match Stata's two-sided Pearson tails", {
  ref <- haven::read_dta(test_path("fixtures", "stata", "random-triples.dta"))
  expect_equal(nrow(ref), 160)
  for (kind in c("none", "aw")) {
    cases <- ref[ref$wt == kind, ]
    x <- as.vector(t(as.matrix(cases[2:4])))
    w <- as.vector(t(as.matrix(cases[5:7])))
    d <- data.frame(x, y = 2 * x, w, g = rep(seq_len(nrow(cases)), each = 3))
    out <- if (kind == "none") {
      pwcorr(d, x, y, .by = g)
    } else {
      pwcorr(d, x, y, .by = g, .wt = w, .wt_type = "analytic")
    }
    expect_true(all(abs(out$r - cases$r) <= 1e-12))
    expect_true(all(abs(out$p - cases$p) <= 1e-12))
  }
})
