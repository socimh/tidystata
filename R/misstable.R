#' Tabulate missing values
#'
#' Summarize missing values by variable (`misstable summarize`) or tabulate
#' missingness patterns across rows (`misstable patterns`), following Stata's
#' `misstable` command.
#'
#' @inheritParams tidystata_args
#' @param ... <[`tidy-select`][dplyr_tidy_select]> or
#'   <[`data-masking`][args_data_masking]> Columns to select or compute with
#'   [select_or_transmute()]. Existing columns, selection helpers, and named
#'   expressions can be mixed. Omit to check all columns except grouping keys.
#' @param .patterns If `TRUE`, tabulate missingness patterns instead of
#'   summarizing individual variables.
#' @param .all If `TRUE`, include variables without missing values in either
#'   mode. Defaults to `FALSE`, as in Stata.
#'
#' @returns An ungrouped table in the input's table class, with any grouping
#'   keys and:
#' * By default, one row per checked variable and group, with `variable`,
#'   `miss_n` (missing count), `miss_pct` (missing percentage), and `n`
#'   (observed count). No checked variables gives zero rows.
#' * With `.patterns = TRUE`, one row per observed pattern and group, with a `1`
#'   (observed) or `0` (missing) column per checked variable, plus `n`
#'   (frequency) and `percent`. With no checked variables, each nonempty group
#'   has one row containing only its keys, `n`, and `percent`.
#'
#' Percentages range from zero to 100 within each group. Summary rows for
#' zero-row ungrouped inputs have zero counts and `NA` percentages when `.all =
#' TRUE`; empty inputs have no pattern rows.
#'
#' @details
#' Atomic missingness follows `is.na()`, including `NaN`, haven's tagged missing
#' values, and SPSS user-missing codes and ranges. In ordinary list columns,
#' scalar `NA` elements are missing but `NULL` elements are observed. Matrix
#' and data-frame columns follow [vctrs::vec_detect_missing()] row semantics:
#' a row is missing only when all its components are missing. In a list-backed
#' matrix, a component is missing when it is `NULL`; a scalar `NA` cell is
#' observed, unlike an `NA` element in an ordinary list column.
#'
#' Computed columns are evaluated on ungrouped working data before missingness
#' is summarized within groups. Create columns with grouped [dplyr::mutate()]
#' first when a calculation needs to run separately within each group.
#'
#' Empty strings count as missing. Strings containing only spaces are observed.
#'
#' With `.all = FALSE`, variables are checked only if they contain missing
#' values anywhere in the input. A message is displayed when none do. Summary
#' rows follow selection order within each group; patterns follow decreasing
#' frequency, with ties preferring observed values column by column. Grouping
#' keys must not conflict with output column names. Pattern variables must also
#' differ from grouping keys and the names `n` and `percent`.
#'
#' @examples
#' # Summarize missing values
#' misstable(lifeexp)
#'
#' misstable(lifeexp, .all = TRUE)
#'
#' # Tabulate missingness patterns
#' misstable(lifeexp, .patterns = TRUE)
#'
#' # Select variables and group observations
#' misstable(lifeexp, gnppc, safewater, .by = region)
#'
#' # Check an existing column alongside a computed column
#' misstable(lifeexp, gnppc, water_share = safewater / 100, .all = TRUE)
#' @family inspection functions
#' @export
misstable <- function(
  .data,
  ...,
  .by = NULL,
  .patterns = FALSE,
  .all = FALSE
) {
  check_data_frame(.data)
  check_bool(.patterns)
  check_bool(.all)
  by <- rlang::enquo(.by)
  template <- .data
  .data <- aggregation_working_data(
    .data,
    override_groups = !rlang::quo_is_null(by)
  )
  # Bare column names and one range need no expression evaluation. Keep
  # computed, renamed and injected selections on the ordinary path.
  simple <- misstable_selection(
    dplyr::ungroup(.data),
    by,
    substitute(list(...))
  )
  group_vars <- if (is.null(simple) || rlang::quo_is_null(by)) {
    extract_group_var(
      if (rlang::quo_is_null(by)) .data else dplyr::ungroup(.data),
      by
    )
  } else {
    simple$group
  }
  reserved <- if (.patterns) {
    c("n", "percent")
  } else {
    c("variable", "miss_n", "miss_pct", "n")
  }
  clash <- group_vars[group_vars %in% reserved]
  if (length(clash)) {
    cli::cli_abort(
      "Grouping column {.var {clash[[1L]]}} clashes with a result column; rename it first."
    )
  }
  .data <- dplyr::ungroup(.data)
  values <- if (is.null(simple)) {
    remove_group_vars(.data, ..., group_vars = group_vars)
  } else {
    .data[simple$vars[!simple$vars %in% group_vars]]
  }
  # For grouped counts we can omit complete columns after the native scan.
  direct <- (.all || (!.patterns && length(group_vars) == 1L)) &&
    length(values) > 0L &&
    length(values) <= 12L &&
    nrow(.data) >= 10000L &&
    nrow(.data) <= .Machine$integer.max &&
    all(vapply(values, row_plain_numeric, logical(1))) &&
    !any(vapply(values, function(x) !is.null(dim(x)), logical(1)))
  if (
    direct &&
      .patterns &&
      !length(group_vars) &&
      !any(names(values) %in% c("n", "percent"))
  ) {
    hist <- observed_histogram(values)
    n <- hist[hist > 0L]
    code <- which(hist > 0L) - 1L
    idx <- order(-n, -code)
    indicators <- lapply(rev(seq_along(values) - 1L), function(bit) {
      bitwAnd(bitwShiftR(code[idx], bit), 1L)
    })
    table <- tibble::new_tibble(stats::setNames(indicators, names(values)))
    table$n <- n[idx]
    table$percent <- table$n / nrow(.data) * 100
    return(table_restore(table, template))
  }
  compact_key <- !.patterns &&
    length(group_vars) == 1L &&
    typeof(.data[[group_vars]]) == "integer" &&
    is.null(attributes(.data[[group_vars]])) &&
    length(attributes(.data)) == 3L
  if (compact_key && direct) {
    compact <- missing_integer_groups(.data[[group_vars]], values, TRUE)
    if (!is.null(compact)) {
      keys <- tibble::new_tibble(stats::setNames(compact[1L], group_vars))
      counts <- compact[[3L]]
      if (!.all) {
        keep <- rowSums(matrix(counts, nrow = length(values))) > 0L
        if (!any(keep)) {
          cli::cli_inform("No missing values in the selected variables.")
        }
        values <- values[keep]
        counts <- counts[keep]
      }
      out <- missing_summary_table(keys, compact[[2L]], names(values), counts)
      return(table_restore(out, template))
    }
  }
  # Ordinary lists follow is.na(); structured columns need one mask per row.
  missing <- lapply(values, function(x) {
    if (is.list(x) && !is.data.frame(x) && is.null(dim(x))) {
      unname(is.na(x))
    } else {
      stata_missing(x)
    }
  })
  if (!.all) {
    missing <- missing[vapply(missing, any, logical(1))]
    if (!length(missing) && length(values)) {
      cli::cli_inform("No missing values in the selected variables.")
    }
  }
  if (compact_key && !direct && length(missing)) {
    compact <- missing_integer_groups(.data[[group_vars]], missing, FALSE)
    if (!is.null(compact)) {
      keys <- tibble::new_tibble(stats::setNames(compact[1L], group_vars))
      out <- missing_summary_table(
        keys,
        compact[[2L]],
        names(missing),
        compact[[3L]]
      )
      return(table_restore(out, template))
    }
  }
  groups <- group_locations(.data, group_vars)
  out <- if (.patterns) {
    misstable_patterns(missing, groups, group_vars)
  } else {
    misstable_summary(missing, groups)
  }
  table_restore(out, template)
}

# Resolve bare names or a single range such as `q1:q4` from the syntax alone.
misstable_selection <- function(data, by, dots) {
  args <- as.list(dots)[-1L]
  if (
    length(args) != 1L ||
      !is.null(names(args)) ||
      !rlang::is_call(args[[1L]], ":", n = 2L)
  ) {
    return(aggregation_selection(data, by, dots, multi = TRUE))
  }
  ends <- as.list(args[[1L]])[-1L]
  if (!all(vapply(ends, is.symbol, logical(1)))) {
    return(NULL)
  }
  index <- match(as.character(ends), names(data))
  if (anyNA(index)) {
    return(NULL)
  }
  simple <- aggregation_selection(data, by, quote(list()), multi = TRUE)
  if (!is.null(simple)) {
    simple$vars <- names(data)[seq.int(index[1L], index[2L])]
  }
  simple
}

misstable_summary <- function(missing, groups) {
  locs <- groups$locs
  width <- length(missing)
  # Fill one column of counts per variable, then stack in group order.
  counts <- matrix(0L, nrow = width, ncol = length(locs))
  for (j in seq_along(missing)) {
    mask <- missing[[j]]
    counts[j, ] <- vapply(locs, function(loc) sum(mask[loc]), integer(1))
  }
  missing_summary_table(
    groups$keys,
    lengths(locs),
    names(missing),
    as.integer(counts)
  )
}

missing_summary_table <- function(keys, group_sizes, variables, miss_n) {
  width <- length(variables)
  sizes <- rep(group_sizes, each = width)
  pct <- miss_n / sizes * 100
  pct[sizes == 0L] <- NA_real_
  keys <- vctrs::vec_slice(keys, rep(seq_along(group_sizes), each = width))
  stats <- list(
    variable = rep(as.character(variables), length(group_sizes)),
    miss_n = miss_n,
    miss_pct = pct,
    n = sizes - miss_n
  )
  # Grouping names that clash with these columns were rejected on entry.
  # The keys also carry any attributes of the input table.
  shape <- attributes(keys)
  out <- c(as.list(keys), stats)
  shape$names <- names(out)
  # Compact row names, or printing would mark them as custom.
  shape$row.names <- .set_row_names(length(sizes))
  attributes(out) <- shape
  out
}

misstable_patterns <- function(
  missing,
  groups,
  group_vars,
  call = rlang::caller_env()
) {
  clash <- intersect(names(missing), c("n", "percent", group_vars))
  if (length(clash)) {
    cli::cli_abort(
      "Variable {.var {clash[[1L]]}} clashes with a pattern table column; rename it first.",
      call = call
    )
  }
  out <- lapply(seq_along(groups$locs), function(i) {
    loc <- groups$locs[[i]]
    if (!length(loc)) {
      return(NULL)
    }
    packed <- missing_pattern_counts(missing, loc)
    if (!is.null(packed)) {
      table <- tibble::new_tibble(lapply(missing, function(x) {
        as.integer(!x[packed[[1L]]])
      }))
      n <- packed[[2L]]
    } else {
      rows <- tibble::new_tibble(
        lapply(missing, function(x) as.integer(!x[loc])),
        nrow = length(loc)
      )
      patterns <- vctrs::vec_group_loc(rows)
      n <- lengths(patterns$loc)
      table <- patterns$key
    }
    # Most frequent first; ties put observed values first, column by column.
    order <- do.call(base::order, c(list(-n), lapply(unname(table), `-`)))
    table <- vctrs::vec_slice(table, order)
    table$n <- n[order]
    table$percent <- table$n / length(loc) * 100
    keys <- vctrs::vec_slice(groups$keys, rep(i, nrow(table)))
    dplyr::bind_cols(keys, table)
  })
  empty <- tibble::as_tibble(
    c(
      lapply(missing, function(x) integer()),
      list(n = integer(), percent = numeric())
    ),
    .name_repair = "minimal"
  )
  vctrs::vec_rbind(dplyr::bind_cols(groups$keys[0L, ], empty), !!!out)
}
