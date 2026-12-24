people <- tibble::tibble(id = 1:3, age = c(30, 41, 25))
income <- tibble::tibble(id = c(2L, 3L, 4L), income = c(10, 20, 30))

test_that("stata_merge() keeps all rows and records Stata's _merge groups", {
  expect_message(
    out <- stata_merge(people, income, "1:1", by = "id"),
    "Not matched"
  )
  expect_identical(out$id, c(1L, 2L, 3L, 4L))
  expect_identical(out$age, c(30, 41, 25, NA))
  expect_identical(out$income, c(NA, 10, 20, 30))
  expect_identical(
    as.character(out$.merge),
    c("master only", "matched", "matched", "using only")
  )
  expect_identical(
    levels(out$.merge),
    c("master only", "using only", "matched")
  )
})

test_that("the merge report counts each group", {
  report <- merge_report(
    c(master = 1L, using = 1L, match = 2L),
    ".merge"
  )
  lines <- strsplit(report, "\n", fixed = TRUE)[[1]]
  expect_match(lines[[3]], "Not matched +2$")
  expect_match(lines[[4]], "from master +1 +\\(\\.merge == \"master only\"\\)")
  expect_match(lines[[7]], "Matched +2 +\\(\\.merge == \"matched\"\\)")
  expect_silent(stata_merge(people, income, "1:1", by = "id", report = FALSE))
})

test_that("relationships are checked before joining", {
  members <- tibble::tibble(hh = c(1, 1, 2), person = 1:3)
  households <- tibble::tibble(hh = 1:2, region = c("north", "south"))
  out <- stata_merge(members, households, "m:1", by = "hh", report = FALSE)
  expect_identical(out$region, c("north", "north", "south"))
  expect_error(
    stata_merge(members, households, "1:1", by = "hh", report = FALSE),
    "does not uniquely identify rows in the master data"
  )
  expect_error(
    stata_merge(households, members, "m:1", by = "hh", report = FALSE),
    "does not uniquely identify rows in the using data"
  )
  expect_identical(
    nrow(stata_merge(households, members, "1:m", by = "hh", report = FALSE)),
    3L
  )
  expect_error(stata_merge(people, income, by = "id"), "Specify the key")
  expect_error(stata_merge(people, income, "m:m", by = "id"), "must be one of")
  expect_error(
    stata_merge(people, income, "1:1", by = "pid"),
    "not found in `.data`"
  )
})

test_that("keep, assert and generate follow Stata's options", {
  matched <- stata_merge(
    people,
    income,
    "1:1",
    by = "id",
    keep = "match",
    report = FALSE
  )
  expect_identical(matched$id, c(2L, 3L))
  expect_error(
    stata_merge(
      people,
      income,
      "1:1",
      by = "id",
      assert = "match",
      report = FALSE
    ),
    "found 1 master only row\\(s\\) and 1 using only row\\(s\\)"
  )
  expect_no_error(
    stata_merge(
      people,
      income,
      "1:1",
      by = "id",
      assert = c("master", "using", "match"),
      report = FALSE
    )
  )
  bare <- stata_merge(
    people,
    income,
    "1:1",
    by = "id",
    generate = NULL,
    report = FALSE
  )
  expect_identical(names(bare), c("id", "age", "income"))
  named <- stata_merge(
    people,
    income,
    "1:1",
    by = "id",
    generate = "_merge",
    report = FALSE
  )
  expect_true("_merge" %in% names(named))
  expect_error(
    stata_merge(people, income, "1:1", by = "id", generate = "age"),
    "already exists"
  )
  expect_error(
    stata_merge(people, income, "1:1", by = "id", keep = "both"),
    "must contain"
  )
})

test_that("keys with different names and shared columns follow Stata", {
  other <- tibble::tibble(
    person = c(1L, 2L),
    age = c(99, 99),
    job = c("a", "b")
  )
  expect_message(
    out <- stata_merge(
      people,
      other,
      "1:1",
      by = c(id = "person"),
      report = FALSE
    ),
    "Kept the values from `.data`.*`age`"
  )
  expect_identical(out$age, c(30, 41, 25))
  expect_identical(out$job, c("a", "b", NA))
})

test_that("composite renamed keys keep master order and user marker columns", {
  master <- dplyr::group_by(
    tibble::tibble(
      hh = c(2L, 1L, 2L, 1L),
      wave = c(2L, 1L, 2L, 2L),
      .tidystata_in_master = c("m1", "m2", "m3", "m4")
    ),
    hh
  )
  using <- tibble::tibble(
    household = c(1L, 2L, 3L),
    period = c(1L, 2L, 1L),
    value = c(10, 20, 30),
    .tidystata_in_using = c("u1", "u2", "u3")
  )
  before_master <- master
  before_using <- using
  join <- function(left, right) {
    stata_merge(
      left,
      right,
      "m:1",
      by = c(hh = "household", wave = "period"),
      report = FALSE
    )
  }
  match_levels <- c("master only", "using only", "matched")
  expected <- tibble::tibble(
    hh = c(2L, 1L, 2L, 1L, 3L),
    wave = c(2L, 1L, 2L, 2L, 1L),
    .tidystata_in_master = c("m1", "m2", "m3", "m4", NA),
    value = c(20, 10, 20, NA, 30),
    .tidystata_in_using = c("u2", "u1", "u2", NA, "u3"),
    .merge = factor(
      c("matched", "matched", "matched", "master only", "using only"),
      levels = match_levels
    )
  )
  expect_identical(join(master, using), expected)
  expect_identical(
    join(master, using[0, ]),
    tibble::tibble(
      hh = master$hh,
      wave = master$wave,
      .tidystata_in_master = master$.tidystata_in_master,
      value = rep(NA_real_, 4),
      .tidystata_in_using = rep(NA_character_, 4),
      .merge = factor(rep("master only", 4), levels = match_levels)
    )
  )
  expect_identical(
    join(master[0, ], using),
    tibble::tibble(
      hh = using$household,
      wave = using$period,
      .tidystata_in_master = rep(NA_character_, 3),
      value = using$value,
      .tidystata_in_using = using$.tidystata_in_using,
      .merge = factor(rep("using only", 3), levels = match_levels)
    )
  )
  expect_identical(join(master[0, ], using[0, ]), expected[0, ])
  expect_identical(master, before_master)
  expect_identical(using, before_using)
})

test_that("missing keys match each other and containers are kept", {
  left <- data.frame(id = c(NA, 1), x = 1:2)
  right <- data.frame(id = c(NA, 2), y = 3:4)
  out <- stata_merge(left, right, "1:1", by = "id", report = FALSE)
  expect_identical(
    as.character(out$.merge),
    c("matched", "master only", "using only")
  )
  expect_false(inherits(out, "tbl_df"))
  skip_if_not_installed("data.table")
  table <- data.table::as.data.table(people)
  expect_s3_class(
    stata_merge(table, income, "1:1", by = "id", report = FALSE),
    "data.table"
  )
})

test_that("stata_merge() reports invalid input and failed assertions", {
  expect_snapshot(error = TRUE, {
    stata_merge(people, 1:3, "1:1", by = "id")
    stata_merge(people, income)
    stata_merge(people, income, "1:1", by = 1)
    stata_merge(people, income, "1:1", by = "id", keep = "both")
    stata_merge(people, income, "1:1", by = "missing_key")
    stata_merge(people, income, "1:1", by = "id", generate = "age")
    stata_merge(
      tibble::tibble(id = c(1, 1)),
      income,
      "1:1",
      by = "id",
      report = FALSE
    )
    stata_merge(people, income, "1:1", by = "id", assert = "match")
  })
})

test_that("a using column named like a renamed master key is dropped", {
  master <- tibble::tibble(id = 1:2, v = 1)
  using <- tibble::tibble(pid = 1:2, id = 9, w = 2)
  expect_message(
    out <- stata_merge(
      master,
      using,
      "1:1",
      by = c(id = "pid"),
      report = FALSE
    ),
    "Kept the values from `.data`"
  )
  expect_named(out, c("id", "v", "w", ".merge"))
  expect_identical(out$id, 1:2)
})


test_that("shared columns retain using-only values and matched master missingness", {
  master <- tibble::tibble(
    id = c(2L, 1L),
    age = c(NA_integer_, 10L),
    date = as.Date(c(NA, "2024-01-01")),
    .tidystata_in_shared = c("first", "second")
  )
  using <- tibble::tibble(
    pid = c(2L, 3L),
    id = c(200L, 300L),
    age = c(99L, 30L),
    date = as.Date(c("2024-02-01", "2024-03-01")),
    .tidystata_in_shared = c("ignored", "third")
  )
  expected <- tibble::tibble(
    id = c(2L, 1L, 3L),
    age = c(NA_integer_, 10L, 30L),
    date = as.Date(c(NA, "2024-01-01", "2024-03-01")),
    .tidystata_in_shared = c("first", "second", "third"),
    .merge = factor(
      c("matched", "master only", "using only"),
      levels = c("master only", "using only", "matched")
    )
  )
  before_master <- master
  before_using <- using
  for (frame in list(master, as.data.frame(master))) {
    out <- suppressMessages(stata_merge(
      frame,
      using,
      "1:1",
      by = c(id = "pid"),
      report = FALSE
    ))
    expect_identical(class(out), class(frame))
    expect_identical(tibble::as_tibble(out), expected)
  }
  if (requireNamespace("data.table", quietly = TRUE)) {
    table <- data.table::as.data.table(master)
    out <- suppressMessages(stata_merge(
      table,
      using,
      "1:1",
      by = c(id = "pid"),
      report = FALSE
    ))
    expect_s3_class(out, "data.table")
    expect_identical(tibble::as_tibble(out), expected)
    expect_identical(tibble::as_tibble(table), master)
  }
  expect_identical(master, before_master)
  expect_identical(using, before_using)
})

test_that("shared columns use compatible types only when using-only rows need them", {
  master <- tibble::tibble(id = 1L, score = 10L)
  matched <- tibble::tibble(id = 1L, score = "ignored")
  expect_identical(
    suppressMessages(stata_merge(
      master,
      matched,
      "1:1",
      by = "id",
      generate = NULL,
      report = FALSE
    )),
    master
  )
  using <- tibble::tibble(id = 2L, score = 2.5)
  out <- suppressMessages(stata_merge(
    master,
    using,
    "1:1",
    by = "id",
    generate = NULL,
    report = FALSE
  ))
  expect_identical(out$score, c(10, 2.5))
  expect_error(
    suppressMessages(stata_merge(
      master,
      tibble::tibble(id = 2L, score = "incompatible"),
      "1:1",
      by = "id",
      report = FALSE
    )),
    class = "vctrs_error_incompatible_type"
  )
})

test_that("the match report counts kept rows, as in Stata", {
  a <- tibble::tibble(id = 1:3)
  b <- tibble::tibble(id = 2:5)
  report <- function(...) {
    text <- character()
    withCallingHandlers(
      try(stata_merge(a, b, "1:1", by = "id", ...), silent = TRUE),
      message = function(m) {
        text <<- conditionMessage(m)
        invokeRestart("muffleMessage")
      }
    )
    lines <- strsplit(text, "\n")[[1]]
    value <- function(label) {
      line <- grep(paste0("^ *", label), lines, value = TRUE)
      as.integer(sub("^ *[a-zA-Z ]+? +([0-9]+).*$", "\\1", line, perl = TRUE))
    }
    vapply(
      c("Not matched", "from master", "from using", "Matched"),
      value,
      integer(1),
      USE.NAMES = FALSE
    )
  }
  expect_identical(report(), c(3L, 1L, 2L, 2L))
  expect_identical(report(keep = "match"), c(0L, 0L, 0L, 2L))
  expect_identical(report(keep = c("master", "match")), c(1L, 1L, 0L, 2L))
  expect_identical(report(keep = "using"), c(2L, 0L, 2L, 0L))
  # A failed assertion still shows the rows that caused it.
  expect_identical(
    report(keep = "match", assert = "match"),
    c(3L, 1L, 2L, 2L)
  )
})
