# Every exported function, argument name, default value and result column is
# chosen by the maintainer. These tests fail when one is added, renamed, removed
# or changed without updating the lists. See "Approval of names" and
# "Compatibility after 0.5.0" in CONTRIBUTING.md before changing the files.
approved_lines <- function(file) {
  lines <- readLines(test_path(file), encoding = "UTF-8")
  lines[nzchar(lines) & !startsWith(lines, "#")]
}

approved_text <- function(x) {
  paste(trimws(deparse(x, width.cutoff = 500L)), collapse = " ")
}

approved_signature <- function(name) {
  arguments <- formals(getExportedValue("tidystata", name))
  defaults <- vapply(arguments, approved_text, character(1))
  arguments <- ifelse(
    nzchar(defaults),
    paste(names(arguments), "=", defaults),
    names(arguments)
  )
  paste0(name, "(", paste(arguments, collapse = ", "), ")")
}

# One line per result: columns in order, then attributes such as `chi2`.
approved_columns <- function(call, data) {
  env <- list2env(data, parent = asNamespace("tidystata"))
  out <- suppressMessages(suppressWarnings(eval(call, env)))
  describe <- function(table) {
    extra <- setdiff(
      names(attributes(table)),
      c("names", "row.names", "class")
    )
    extra <- vapply(
      extra,
      function(x) {
        paste0("; ", x, ": ", paste(names(attr(table, x)), collapse = " "))
      },
      character(1)
    )
    paste0(paste(names(table), collapse = " "), paste(extra, collapse = ""))
  }
  prefix <- approved_text(call)
  if (is.data.frame(out)) {
    paste0(prefix, " -> ", describe(out))
  } else {
    paste0(prefix, "$`", names(out), "` -> ", vapply(out, describe, ""))
  }
}

approved_calls <- expression(
  tab(d, g),
  tab(d, g, h),
  tab(d, h, .by = g),
  tab1(d, g, h),
  tab1(d, g, h, .type = "tibble"),
  tab2(d, g, h),
  tab2(d, g, h, .chi2 = TRUE, .exact = TRUE),
  tab2(d, g, h, .by = k),
  fre(d, g),
  fre1(d, g, h),
  fre2(d, g, h),
  mrtab(d, q1, q2),
  mrtab(d, q1, q2, .by = g),
  summ(d, x),
  summ(d, x, .name = TRUE),
  summ(d, x, y),
  summ(d, x, y, .by = g),
  summ(d, x, y, .detail = TRUE),
  summ(d, x, day),
  summ(d, x, day, .type = "table"),
  summ(d, day, .detail = TRUE),
  tabstat(d, x, y),
  tabstat(d, x, y, .by = g),
  tabstat(d, x, y, .stat = c("p10", "p50", "missing")),
  codebook(d),
  codebook(d, .detail = TRUE),
  codebook(labelled, .detail = TRUE),
  misstable(d),
  misstable(d, .by = g),
  misstable(d, x, q1, .patterns = TRUE),
  misstable(d, x, q1, .patterns = TRUE, .by = g),
  corr(d, x, y),
  corr(d, x, y, .by = g),
  corr(d, x, y, .wide = TRUE),
  pwcorr(d, x, y),
  pwcorr(d, x, y, .by = g),
  pwcorr(d, x, y, .wide = TRUE),
  spearman(d, x, y),
  spearman(d, x, y, .by = g),
  spearman(d, x, y, .wide = TRUE),
  variables(d),
  variables(labelled),
  variables_search(d, "q"),
  ds(d, .type = "table"),
  ds(d, .type = "tibble"),
  duplicates_report(d, g),
  duplicates_tag(d, g),
  duplicates_list(d, g),
  as_dummy(d, g),
  stata_merge(d, using, "m:1", by = "g", report = FALSE)
)

approved_data <- function() {
  d <- tibble::tibble(
    g = c("a", "a", "a", "b", "b", "b"),
    h = c("u", "v", "u", "v", "v", "u"),
    k = c(1L, 1L, 1L, 1L, 2L, 2L),
    x = c(1, 2, NA, 4, 6, 5),
    y = c(3, 1, 2, 6, 5, 7),
    q1 = c(1, 0, 1, NA, 1, 0),
    q2 = c(0, 1, 1, 0, 1, 1),
    day = as.Date("2026-01-01") + 0:5,
    ok = c(TRUE, FALSE, NA, TRUE, TRUE, FALSE)
  )
  labelled <- d
  attr(labelled$x, "label") <- "Score"
  using <- tibble::tibble(g = c("a", "b"), z = 1:2)
  list(d = d, labelled = labelled, using = using)
}

test_that("exported functions, arguments and defaults are approved", {
  approved <- approved_lines("approved-names.txt")
  exports <- sort(getNamespaceExports("tidystata"), method = "radix")
  current <- vapply(exports, approved_signature, "", USE.NAMES = FALSE)
  expect_identical(setdiff(current, approved), character())
  expect_identical(setdiff(approved, current), character())
})

test_that("result columns and attributes are approved", {
  approved <- approved_lines("approved-columns.txt")
  current <- unlist(lapply(approved_calls, approved_columns, approved_data()))
  expect_identical(setdiff(current, approved), character())
  expect_identical(setdiff(approved, current), character())
})
