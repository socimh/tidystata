#' Frequency tables and cross-tabulations
#'
#' @description
#' Create Stata-style frequency tables using joint counts, separate one-way
#' tables, or pairwise cross-tabulations:
#'
#' * `tab()`: Count combinations of selected variables in one long-format
#'   table with frequencies and percentages.
#' * `fre()`: Count the same combinations as `tab()`, adding totals and
#'   displaying value labels.
#' * `tab1()`: Tabulate each variable separately, returning a one-way
#'   frequency table for each variable.
#' * `fre1()`: Tabulate each variable separately as in `tab1()`, adding totals
#'   and displaying value labels.
#' * `tab2()`: Cross-tabulate every pair of selected variables, returning
#'   wide contingency tables with categories in rows and columns.
#' * `fre2()`: Cross-tabulate every pair as in `tab2()`, adding marginal totals
#'   and displaying row-category labels. Column headers retain category codes.
#'
#' @param .data An in-memory data frame, tibble, or data.table. `tab()`,
#'   `tab1()`, `fre()`, and `fre1()` also accept an atomic vector (without
#'   selectors or `.by`). Collect lazy tables first. Spatial geometry columns
#'   are excluded.
#' @param ... <[`tidy-select`][dplyr_tidy_select]> or
#'   <[`data-masking`][args_data_masking]> Variables to tabulate, or named
#'   expressions such as `high = score >= 70`. Defaults to all columns except
#'   active grouping keys. Without explicit `.by`, `tab2()` and `fre2()` treat
#'   inherited grouping columns as ordinary variables. Select at least two
#'   variables for cross-tabulation.
#' @param .by <[`tidy-select`][dplyr_tidy_select]> Optional grouping columns.
#'   For one-way and joint tables, existing [dplyr::group_by()] groups are
#'   inherited unless `.by` is supplied. `tab2()` and `fre2()` require
#'   explicit `.by` to create separate cross-tables for each group. Grouping
#'   keys are not tabulated; a message says so when nothing else is selected.
#' @param .desc If `TRUE`, sort categories by decreasing frequency within each
#'   group; missing categories remain last. Defaults to `FALSE`.
#' @param .group_order Order group blocks by `"keys"` (default) or decreasing
#'   `"frequency"` (weighted totals when weights are supplied). Groups with
#'   any missing key, including an empty string, follow complete-key groups.
#'   Within each set, frequency ties follow key order. Does not change
#'   category order within groups.
#' @param .total If `TRUE`, add totals, as in the corresponding `fre()` family
#'   function. Defaults to `FALSE` for `tab()`, `tab1()`, and `tab2()`; the
#'   `fre()` family always includes totals.
#' @param .missing Include missing measured categories in counts, percentages
#'   and tests, like Stata's `tabulate, missing`. Defaults to `TRUE`. Each
#'   variable or pair uses its own sample. Group keys are kept separately.
#' @param .wt Optional numeric column or one weight per input row. Zero and
#'   missing weights exclude rows. Negative weights are invalid.
#' @param .wt_type `"frequency"` (default) or `"analytic"`. Frequency weights
#'   are summed as counts; analytic weights are normalized within groups.
#'   See Details for the formulas.
#' @param .type Output form, where supported. `tab()` has no `.type` argument.
#'
#'   * `"list"` is the default for `tab1()` and `fre1()`: one table per selected
#'     variable, retaining the input's table class where supported.
#'   * `"auto"` is the default for `fre()`, `tab2()`, and `fre2()`: retain the
#'     input's table class where supported.
#'   * `"tibble"` returns tibbles regardless of the input's table class. For
#'     `tab1()` and `fre1()`, it also combines the variable tables into one.
#'   * `"flextable"` returns formatted tables and requires the optional
#'     flextable package. It is available for `fre()`, `fre1()`, `tab2()`, and
#'     `fre2()`; `tab2()` also requires `.total = TRUE`.
#'
#'   For `tab2()` and `fre2()`, multiple pairs or explicit `.by` groups still
#'   produce lists; `.type` controls each table inside the list.
#' @param .flip If `TRUE`, exchange the row and column variables in a
#'   cross-tabulation. Defaults to `FALSE`.
#' @param .drop Keep only observed categories by default. Set to `FALSE`
#'   to include unused factor levels and declared haven value labels with
#'   zero counts. Within observed groups, declared axes cross with observed
#'   combinations of other keys. Missing codes only appear when observed.
#'   Expansion is limited to one million cells per expanded table.
#' @param .fisher Report a two-sided Fisher exact test. After removing
#'   zero margins, each table must be 2 by 2. Use unweighted data or whole
#'   frequency weights. As for `.chi2`, visible missing categories count.
#'   Stata also supports exact tests of larger tables.
#'   The `"fisher"` attribute contains `p_value`, the conditional `odds_ratio`
#'   and 95% limits `conf_low` and `conf_high`. Flextables use a footer.
#' @param .pct For wide tables, return counts (`"none"`, the default) or
#'   numeric percentages of the displayed `"row"`, `"column"`, or `"overall"`
#'   table total, on a 0–100 scale.
#' @param .chi2 If `TRUE`, report Pearson's chi-square test and Cramer's V for
#'   cross-tabulations. Analytic weights are not supported for this test.
#'
#' @returns A table or list of tables, depending on the function:
#'
#' * `tab()` and `fre()` return one row per observed combination of selected
#'   categories and grouping keys, followed by `n`, `percent`, `cum`, `valid`,
#'   and `valid_cum`. The `fre()` variant adds total rows.
#' * `tab1()` and `fre1()` return named lists of one-variable frequency tables.
#'   Each contains a `value` column and the same five statistics. Use
#'   `.type = "tibble"` to combine them, adding a `variable` column.
#' * `tab2()` and `fre2()` return wide cross-tabulations: rows represent
#'   categories of one variable, columns represent categories of the other,
#'   and cells contain counts by default. `fre2()` adds margins. Multiple pairs
#'   or explicit `.by` groups produce lists of tables.
#'
#' For two selected variables, `tab()` and `tab2()` represent the same joint
#' frequencies in different layouts: `tab()` provides a long table with
#' percentages, whereas `tab2()` defaults to a wide count table. With
#' three or more variables, `tab()` counts their joint combinations, while
#' `tab2()` produces a separate table for each variable pair.
#'
#' Results are ungrouped and retain the input table class where supported.
#' For non-flextable output, chi-square results are stored in the `"chi2"`
#' attribute, with `statistic`, `df`, `p_value`, `cramers_v`, and `n`.
#' Flextables display these results in a footer instead.
#'
#' @details
#' **Counts and percentages**
#'
#' `tab()`, `tab1()`, `fre()` and `fre1()` report the five statistics below.
#' Within each group, `n_i` counts category (or combination) `i`, `N` counts
#' included observations, and `N_valid` counts those complete on every measured
#' variable. All percentages
#' are on a **0–100 scale**.
#'
#' * `n`: Number of observations in the category, or sum of weights if weighted.
#' * `percent`: Percentage of included observations, `100 * n_i / N`.
#' * `cum`: Cumulative `percent`, summed in the displayed category order.
#' * `valid`: Percentage of complete observations, `100 * n_i / N_valid`.
#'   This is `NA` for categories with missing measured values.
#' * `valid_cum`: Cumulative `valid`, in displayed order, omitting missing
#'   measured categories.
#'
#' By default, `percent` includes missing responses and `valid` uses complete
#' observations. With `.missing = FALSE`, both use the complete sample.
#' Missing grouping keys remain ordinary groups.
#'
#' **Missing values and category order**
#'
#' Missingness includes `NA`, `NaN`, empty strings, tagged missing values and
#' SPSS user-missing codes or ranges. When included, Stata's extended missing
#' codes form distinct categories. R also tabulates `NaN` separately from
#' ordinary `NA`. A Stata file stores both as ordinary missing. For a
#' comparison that includes missing categories, map `NaN` to `NA_real_`
#' with `x[is.nan(x)] <- NA_real_` on the numeric columns before tabulating.
#' This preserves tagged missing values. Factors follow their level order. All
#' other categories are sorted by value unless `.desc` requests frequency
#' order. List-column elements are counted as complete values, not flattened.
#'
#' **Weighted counts and percentages**
#'
#' With weight `w_j` for observation `j`:
#'
#' * **Frequency weights** (`.wt_type = "frequency"`): Category counts are
#'   `n_i = sum(w_j)` over observations in that category. Weights must be integers.
#' * **Analytic weights** (`.wt_type = "analytic"`): Weights are rescaled
#'   within each group to sum to its number of rows. Category counts sum the
#'   rescaled weights, so the overall count stays on the sample-size scale.
#' * **Percentages:** Both weight types give the same percentages because the
#'   normalization factor cancels in each group. Cumulative and valid
#'   percentages use the corresponding weighted counts and denominators.
#'
#' Only positive weights enter the table.
#' If `...` is omitted, the weight column is not itself tabulated.
#'
#' **Totals and value labels**
#'
#' `fre()` and `fre1()` append a `"Total"` row within each group and may add
#' `"Valid Total"` and `"Missing Total"` subtotals. Empty strings can appear
#' above `"Valid Total"` to keep the category order. They contribute to missing
#' counts, including `"Missing Total"` when it is shown. `fre2()` adds a
#' marginal total row and column. `fre()` and `fre1()` display value labels.
#' `fre2()` displays row-category labels and uses category codes for column
#' headers. `tab()` and `tab1()` retain underlying category codes and types. Totals
#' may convert a category column to character or introduce a `total` label column.
#' Distinct category codes remain separate even if their labels coincide.
#' When a column or grouping key contains the text `"NA"`, cross-tabs use
#' `"<missing>"` for ordinary missing values in that column's headers or
#' group names, with a numeric suffix if needed. `tab2()` and `fre2()` use
#' `"<empty>"` for an empty-string column category. If different groups still
#' have identical display names, later names receive a numbered suffix.
#' Stacked frequency tables display tags such as `.a` when values are
#' converted to text.
#'
#' **Cross-tabulations and association tests**
#'
#' For each pair and group, `.pct` divides counts (weighted when requested)
#' by the corresponding total after `.flip` and sample selection.
#' Zero denominators give `NA`. With margins, row percentages show the overall
#' column distribution in the bottom row. Column percentages show the overall
#' row distribution in the last column. Overall percentages use the grand
#' total throughout. Tests always use counts before adding margins.
#'
#' With `.chi2 = TRUE`, Pearson's chi-square test uses the
#' displayed categories. Empty rows and columns are excluded from the
#' calculation. Both tests report when they include missing categories.
#' Use `.missing = FALSE` for a complete-case table and test.
#'
#' Let `O_ij` be an observed cell count, `E_ij` its expected count under
#' independence, `r` the number of nonempty rows, `c` the number of nonempty
#' columns, and `N` the total count:
#'
#' * **Expected counts:** `E_ij = row_total_i * column_total_j / N`.
#' * **Pearson's chi-square:** `X^2 = sum((O_ij - E_ij)^2 / E_ij)`.
#' * **Degrees of freedom:** `df = (r - 1) * (c - 1)`.
#' * **p-value:** Upper-tail probability of a chi-square distribution with
#'   `df` degrees of freedom.
#' * **Cramer's V:** `sqrt(X^2 / (N * min(r - 1, c - 1)))`. For 2-by-2 tables,
#'   it is the signed phi coefficient, as in Stata, with the sign of
#'   `O_11 * O_22 - O_12 * O_21`.
#'
#' Frequency weights act as cell counts for the test. Analytic weights are
#' not supported; for complex survey designs, use `survey::svychisq()`.
#' Cross-tabulation category values become column names, so conflicts with
#' reserved names such as `"total"` may require recoding.
#'
#' **Computed variables and groups**
#'
#' Named expressions in `...` are evaluated before grouping. Use grouped
#' [dplyr::mutate()] first for group-specific computations. Names that conflict
#' with output columns are renamed in the result; the input is unchanged.
#'
#' @name tab
#' @family tabulation functions
#'
#' @examples
#' # Compare the three approaches using the same variables
#' # Joint frequencies: one long table
#' tab(lifeexp, region, high = lexp >= 70)
#'
#' # Separate one-way tables: one for region and one for high
#' tab1(lifeexp, region, high = lexp >= 70)
#'
#' # Two-way cross-tabulation: region by high
#' tab2(lifeexp, region, high = lexp >= 70)
#'
#' # Add totals and display value labels
#' fre(lifeexp, region)
#'
#' fre2(lifeexp, region, high = lexp >= 70)
#'
#' fre2(lifeexp, region, high = lexp >= 70, .pct = "row")
#'
#' # Frequencies within groups
#' tab(lifeexp, high = lexp >= 70, .by = region)
#'
#' # Continuous variables: count each distinct value, then shorten the display
#' tab(lifeexp, lexp) |> print_headtail(n = 6)
#'
#' tab(lifeexp, lexp) |> print_interval(n = 6)
#'
#' # Pearson's chi-square and Cramer's V
#' result <- tab2(lifeexp, region, high = lexp >= 70, .chi2 = TRUE)
#' attr(result, "chi2")
#'
#' trial <- data.frame(arm = rep(1:2, each = 4), yes = c(1, 1, 1, 0, 1, 0, 0, 0))
#' tab2(trial, arm, yes, .fisher = TRUE)
#'
#' tab(factor(c("a", "a"), levels = c("a", "b")), .drop = FALSE)
#'
#' # Frequency weights
#' survey <- tibble::tibble(response = c("yes", "no", "yes"), w = c(2, 1, 3))
#' tab(survey, response, .wt = w)
NULL

#' @export
#' @rdname tab
tab <- function(
  .data,
  ...,
  .by = NULL,
  .desc = FALSE,
  .group_order = c("keys", "frequency"),
  .total = FALSE,
  .wt = NULL,
  .wt_type = c("frequency", "analytic"),
  .drop = TRUE,
  .missing = TRUE
) {
  if (!missing(.drop)) {
    check_bool(.drop)
  }
  check_bool(.desc)
  check_bool(.total)
  if (.total) {
    return(fre(
      .data,
      ...,
      .by = {{ .by }},
      .desc = .desc,
      .group_order = .group_order,
      .wt = {{ .wt }},
      .wt_type = .wt_type,
      .drop = .drop,
      .missing = .missing
    ))
  }
  .group_order <- if (missing(.group_order)) {
    "keys"
  } else {
    rlang::arg_match(.group_order)
  }
  if (!is.data.frame(.data)) {
    .data <- tab_vector_data(.data, ..., .by = {{ .by }})
  }
  template <- .data
  .data <- aggregation_working_data(
    .data,
    override_groups = !rlang::quo_is_null(rlang::enquo(.by))
  )
  # Identify group variables
  by <- rlang::enquo(.by)
  selection <- aggregation_selection(.data, by, substitute(list(...)))
  group_vars <- if (is.null(selection)) {
    extract_group_var(
      if (rlang::quo_is_null(by)) .data else dplyr::ungroup(.data),
      by
    )
  } else {
    selection$group
  }
  if (is.null(selection)) {
    .data <- dplyr::ungroup(.data)
  }
  .wt_type <- if (missing(.wt_type)) "frequency" else rlang::arg_match(.wt_type)
  weighted <- weights_prepare(.data, rlang::enquo(.wt), .wt_type)
  .data <- weights_drop_column(
    weighted$data,
    weighted$column,
    !missing(...),
    group_vars
  )

  # Prepare data
  if (
    !is.null(selection) &&
      identical(class(template), class(.data)) &&
      !.desc &&
      .drop &&
      missing(.missing) &&
      .group_order == "keys" &&
      .wt_type == "frequency" &&
      nrow(.data) < 10000L
  ) {
    small <- tab_selected_integers(.data, selection, weighted$weights, FALSE)
    if (!is.null(small)) return(small)
  }
  .data <- if (!is.null(selection)) {
    .data[c(group_vars, intersect(selection$vars, names(.data)))]
  } else {
    values <- tab_prepare_data(.data, ..., group_vars = group_vars)
    dplyr::bind_cols(
      dplyr::select(.data, dplyr::any_of(group_vars)),
      values
    )
  }

  # Confirm names
  old_names <- names(.data)
  .data <- tab_rename_reserved(.data, "tab()")
  group_vars <- names(.data)[match(group_vars, old_names)]
  check_bool(.missing)
  tab_inform_no_variables(.data, group_vars)

  # Tabulate
  out <- tab_data(
    .data,
    group_vars,
    .desc,
    weights = weighted$weights,
    group_order = .group_order,
    drop = .drop,
    include_missing = .missing,
    weight_type = .wt_type
  )
  if ("...any_miss" %in% names(out)) {
    out$...any_miss <- NULL
  }

  # Output
  table_restore(out, template)
}

#' @export
#' @rdname tab
tab1 <- function(
  .data,
  ...,
  .by = NULL,
  .desc = FALSE,
  .type = c("list", "tibble"),
  .group_order = c("keys", "frequency"),
  .total = FALSE,
  .wt = NULL,
  .wt_type = c("frequency", "analytic"),
  .drop = TRUE,
  .missing = TRUE
) {
  if (!missing(.drop)) {
    check_bool(.drop)
  }
  check_bool(.desc)
  check_bool(.total)
  if (.total) {
    return(fre1(
      .data,
      ...,
      .by = {{ .by }},
      .desc = .desc,
      .type = rlang::arg_match(.type),
      .group_order = .group_order,
      .wt = {{ .wt }},
      .wt_type = .wt_type,
      .drop = .drop,
      .missing = .missing
    ))
  }
  .group_order <- if (missing(.group_order)) {
    "keys"
  } else {
    rlang::arg_match(.group_order)
  }
  if (!is.data.frame(.data)) {
    .data <- tab_vector_data(.data, ..., .by = {{ .by }})
  }
  template <- .data
  .data <- aggregation_working_data(
    .data,
    override_groups = !rlang::quo_is_null(rlang::enquo(.by))
  )
  # Identify group variables
  by <- rlang::enquo(.by)
  selection <- aggregation_selection(.data, by, substitute(list(...)))
  group_vars <- if (is.null(selection)) {
    extract_group_var(
      if (rlang::quo_is_null(by)) .data else dplyr::ungroup(.data),
      by
    )
  } else {
    selection$group
  }
  if (is.null(selection)) {
    .data <- dplyr::ungroup(.data)
  }
  .wt_type <- if (missing(.wt_type)) "frequency" else rlang::arg_match(.wt_type)
  weighted <- weights_prepare(.data, rlang::enquo(.wt), .wt_type)
  .data <- weights_drop_column(
    weighted$data,
    weighted$column,
    !missing(...),
    group_vars
  )

  .type <- if (missing(.type)) "list" else rlang::arg_match(.type)
  if (
    !is.null(selection) &&
      identical(class(template), class(.data)) &&
      !.desc &&
      .drop &&
      missing(.missing) &&
      .group_order == "keys" &&
      .wt_type == "frequency" &&
      .type == "list" &&
      nrow(.data) < 10000L
  ) {
    small <- tab_selected_integers(.data, selection, weighted$weights, TRUE)
    if (!is.null(small)) return(small)
  }
  if (is.null(selection)) {
    keys <- dplyr::select(.data, tidyselect::all_of(group_vars))
    values <- tab_prepare_data(.data, ..., group_vars = group_vars)
    .data <- dplyr::bind_cols(keys, values)
  } else {
    .data <- .data[c(group_vars, intersect(selection$vars, names(.data)))]
  }
  old_names <- names(.data)
  # Measured names become list names or `variable` values, never columns.
  .data <- tab_rename_reserved(.data, "tab1()", group_vars)
  group_vars <- names(.data)[match(group_vars, old_names)]
  check_bool(.missing)
  tab_inform_no_variables(.data, group_vars)

  error_call <- rlang::current_env()
  keys <- .data[group_vars]
  out <- lapply(.data[setdiff(names(.data), group_vars)], function(value) {
    result <- tibble::new_tibble(
      c(as.list(keys), list(value = value)),
      nrow = nrow(.data)
    ) |>
      tab_data(
        group_vars,
        .desc,
        weights = weighted$weights,
        group_order = .group_order,
        drop = .drop,
        include_missing = .missing,
        weight_type = .wt_type,
        call = error_call
      )
    if ("...any_miss" %in% names(result)) {
      result$...any_miss <- NULL
    }
    result
  })

  if (length(out) == 0L && .type[1] == "tibble") {
    return(table_restore(
      dplyr::bind_cols(
        .data[0L, group_vars, drop = FALSE],
        append_tab_list(out)
      ),
      template,
      "tibble"
    ))
  }

  # Bind rows if the type is a tibble
  if (.type[1] == "tibble") {
    out <- append_tab_list(out)
  }

  # Output
  table_restore(out, template, if (.type == "list") "auto" else .type)
}

#' @export
#' @rdname tab
tab2 <- function(
  .data,
  ...,
  .by = NULL,
  .flip = FALSE,
  .total = FALSE,
  .type = c("auto", "tibble", "flextable"),
  .wt = NULL,
  .wt_type = c("frequency", "analytic"),
  .chi2 = FALSE,
  .pct = c("none", "row", "column", "overall"),
  .drop = TRUE,
  .fisher = FALSE,
  .missing = TRUE
) {
  local_wrapper_error_call()
  check_data_frame(.data)
  reject_cross_controls(..., function_name = "tab2()")
  check_bool(.missing)
  check_bool(.flip)
  check_bool(.total)
  check_bool(.chi2)
  if (!missing(.fisher)) {
    check_bool(.fisher)
  }
  if (!missing(.drop)) {
    check_bool(.drop)
  }
  .pct <- if (missing(.pct)) "none" else rlang::arg_match(.pct)
  .type <- rlang::arg_match(.type)
  if (.type == "flextable" && !.total) {
    cli::cli_abort(
      "Flextable cross-tabulation requires {.code .total = TRUE}."
    )
  }
  template <- .data
  by <- rlang::enquo(.by)
  grouped <- !rlang::quo_is_null(by)
  .data <- aggregation_working_data(.data, override_groups = grouped)
  group_vars <- if (grouped) {
    extract_group_var(dplyr::ungroup(.data), by)
  } else {
    character()
  }
  .wt_type <- rlang::arg_match(.wt_type)
  weighted <- weights_prepare(.data, rlang::enquo(.wt), .wt_type)
  .data <- weights_drop_column(
    weighted$data,
    weighted$column,
    !missing(...),
    group_vars
  )
  if (.fisher && !is.null(weighted$weights)) {
    w <- weighted$weights
    if (.wt_type == "analytic" || any(w != floor(w))) {
      cli::cli_abort("{.arg .fisher} requires whole-number frequency weights.")
    }
  }
  if (.chi2 && !is.null(weighted$weights) && .wt_type == "analytic") {
    cli::cli_abort(c(
      "{.arg .chi2} is not available with analytic weights, whose counts are not observation counts.",
      i = "For sampling weights, use {.fn survey::svychisq}."
    ))
  }
  # Prepare data
  keys <- dplyr::ungroup(.data)[group_vars]
  .data <- if (grouped) {
    remove_group_vars(.data, ..., group_vars = group_vars)
  } else {
    input <- tab_ungroup(.data)
    simple <- aggregation_selection(input, by, substitute(list(...)))
    if (is.null(simple)) select_or_transmute(input, ...) else input[simple$vars]
  }
  if (ncol(.data) == 0L) {
    tab_inform_no_variables(keys, group_vars)
    if (.type == "flextable") {
      cli::cli_abort(
        "Flextable cross-tabulation requires two selected variables."
      )
    }
    return(table_restore(tibble::tibble(), template, .type))
  }

  # Confirm names
  tab2_check_vars(.data)
  .data <- tab_rename_reserved(.data, "tab2()")
  if (!grouped) {
    weights <- weighted$weights
    return(tab2_tables(
      .data,
      weights,
      template,
      .flip,
      .total,
      .type,
      .chi2,
      .pct,
      .drop,
      .fisher,
      .missing,
      .wt_type
    ))
  }
  # Like Stata's `by g: tab x y`, one result per group, named "g = value".
  groups <- group_locations(keys, group_vars)
  labels <- tab2_group_labels(groups$keys)
  out <- lapply(seq_along(groups$locs), function(i) {
    loc <- groups$locs[[i]]
    if (.chi2 || .fisher) {
      cli::cli_inform("-> {labels[[i]]}")
    }
    rows <- vctrs::vec_slice(.data, loc)
    weights <- if (is.null(weighted$weights)) {
      NULL
    } else {
      weighted$weights[loc]
    }
    tab2_tables(
      rows,
      weights,
      template,
      .flip,
      .total,
      .type,
      .chi2,
      .pct,
      .drop,
      .fisher,
      .missing,
      .wt_type
    )
  })
  rlang::set_names(out, labels)
}

# Three or more variables: every pairwise table, like Stata's tab2.
tab2_tables <- function(
  .data,
  weights,
  template,
  .flip,
  .total,
  .type,
  .chi2,
  .pct,
  .drop,
  .fisher,
  .missing,
  .wt_type
) {
  rlang::local_error_call(rlang::caller_env())
  if (ncol(.data) <= 2L) {
    return(tab2_pair(
      .data,
      weights,
      template,
      .flip,
      .total,
      .type,
      .chi2,
      .pct,
      .drop,
      .fisher,
      .missing,
      .wt_type
    ))
  }
  pairs <- utils::combn(names(.data), 2L, simplify = FALSE)
  out <- lapply(pairs, function(pair) {
    if (.chi2 || .fisher) {
      cli::cli_inform("-> tabulation of {pair[[1L]]} by {pair[[2L]]}")
    }
    pair_data <- dplyr::select(.data, dplyr::all_of(pair))
    tab2_pair(
      pair_data,
      weights,
      template,
      .flip,
      .total,
      .type,
      .chi2,
      .pct,
      .drop,
      .fisher,
      .missing,
      .wt_type
    )
  })
  names(out) <- vapply(pairs, paste, character(1), collapse = " x ")
  out
}

# Preserve ordinary group names while keeping each table accessible by name.
tab2_group_labels <- function(keys) {
  parts <- lapply(names(keys), function(name) {
    x <- keys[[name]]
    text <- tab_display(x, decode(x))
    if (anyNA(text) && "NA" %in% text) {
      text[is.na(text)] <- tab_unused_header("<missing>", text)
    }
    paste(name, "=", text)
  })
  make.unique(do.call(paste, c(parts, sep = ", ")), sep = " #")
}

#' @export
#' @rdname tab
fre2 <- function(
  .data,
  ...,
  .by = NULL,
  .flip = FALSE,
  .type = c("auto", "tibble", "flextable"),
  .wt = NULL,
  .wt_type = c("frequency", "analytic"),
  .chi2 = FALSE,
  .pct = c("none", "row", "column", "overall"),
  .drop = TRUE,
  .fisher = FALSE,
  .missing = TRUE
) {
  tab2(
    .data,
    ...,
    .by = {{ .by }},
    .flip = .flip,
    .total = TRUE,
    .type = rlang::arg_match(.type),
    .wt = {{ .wt }},
    .wt_type = rlang::arg_match(.wt_type),
    .chi2 = .chi2,
    .pct = rlang::arg_match(.pct),
    .drop = .drop,
    .fisher = .fisher,
    .missing = .missing
  )
}

# One two-way table from exactly two selected columns.
tab2_pair <- function(
  .data,
  weights,
  template,
  .flip,
  .total,
  .type,
  .chi2,
  .pct,
  .drop,
  .fisher,
  .missing,
  .wt_type
) {
  rlang::local_error_call(rlang::caller_env())
  # Flip variables
  if (.flip) {
    .data <- .data |>
      dplyr::relocate(2, 1)
  }

  sample <- tab_sample(.data, character(), weights, .missing, .wt_type)
  .data <- sample$data
  weights <- sample$weights
  # Cross-tabulate
  out <- tab2_data(.data, weights, drop = .drop)
  test <- if (.chi2) xtab_chi2(out) else NULL
  test_missing <- .missing &&
    ((!is.null(test) && !is.na(test$statistic)) || .fisher) &&
    any(vapply(
      .data,
      function(x) !is.list(x) && any(stata_missing(x)),
      logical(1)
    ))
  exact <- if (.fisher) xtab_fisher(out, test_missing) else NULL
  if (test_missing) {
    note <- paste(
      "Missing categories are included in this test.",
      "Use `.missing = FALSE` for complete-case inference."
    )
    rlang::inform(note)
  }
  if (.total) {
    out <- tab2_add_total(out, .data)
  }
  if (.pct != "none") {
    out <- tab2_percent(out, .pct, .total)
  }
  if (.type == "flextable") {
    out <- result_to_flextable(out, character(0), fre2 = TRUE)
    if (!is.null(test)) {
      out <- flextable::add_footer_lines(out, attr(test, "text"))
    }
    if (!is.null(exact)) {
      out <- flextable::add_footer_lines(out, attr(exact, "text"))
    }
    if (test_missing) {
      out <- flextable::add_footer_lines(out, note)
    }
    return(out)
  }

  # Output
  out <- table_restore(out, template, .type)
  if (!is.null(test)) {
    attr(test, "text") <- NULL
    attr(out, "chi2") <- test
  }
  if (!is.null(exact)) {
    attr(exact, "text") <- NULL
    attr(out, "fisher") <- exact
  }
  out
}

#' @export
#' @rdname tab
fre <- function(
  .data,
  ...,
  .by = NULL,
  .desc = FALSE,
  .type = c("auto", "tibble", "flextable"),
  .group_order = c("keys", "frequency"),
  .wt = NULL,
  .wt_type = c("frequency", "analytic"),
  .drop = TRUE,
  .missing = TRUE
) {
  if (!missing(.drop)) {
    check_bool(.drop)
  }
  check_bool(.desc)
  .group_order <- rlang::arg_match(.group_order)
  if (!is.data.frame(.data)) {
    .data <- tab_vector_data(.data, ..., .by = {{ .by }})
  }
  template <- .data
  .data <- aggregation_working_data(
    .data,
    override_groups = !rlang::quo_is_null(rlang::enquo(.by))
  )
  .type <- rlang::arg_match(.type)
  # Identify group variables
  by <- rlang::enquo(.by)
  group_vars <- extract_group_var(
    if (rlang::quo_is_null(by)) .data else dplyr::ungroup(.data),
    by
  )
  .data <- dplyr::ungroup(.data)
  .wt_type <- rlang::arg_match(.wt_type)
  weighted <- weights_prepare(.data, rlang::enquo(.wt), .wt_type)
  .data <- weights_drop_column(
    weighted$data,
    weighted$column,
    !missing(...),
    group_vars
  )

  # Prepare data
  .data_nogroup <- tab_prepare_data(.data, ..., group_vars = group_vars)
  .data <- .data |>
    dplyr::select(dplyr::any_of(group_vars)) |>
    dplyr::bind_cols(.data_nogroup)

  # Confirm names
  old_names <- names(.data)
  .data <- tab_rename_reserved(.data, "fre()")
  group_vars <- names(.data)[match(group_vars, old_names)]
  check_bool(.missing)
  tab_inform_no_variables(.data, group_vars)

  error_call <- rlang::current_env()
  # Tabulate
  out <- .data |>
    tab_data(
      group_vars,
      .desc,
      weights = weighted$weights,
      total = TRUE,
      group_order = .group_order,
      drop = .drop,
      include_missing = .missing,
      weight_type = .wt_type,
      call = error_call
    ) |>
    dplyr::select(-"...any_miss")

  if (.type[1] == "flextable") {
    out <- out |>
      result_to_flextable(group_vars, call = error_call)
  }

  # Output
  if (.type == "flextable") out else table_restore(out, template, .type)
}

#' @export
#' @rdname tab
fre1 <- function(
  .data,
  ...,
  .by = NULL,
  .desc = FALSE,
  .type = c("list", "tibble", "flextable"),
  .group_order = c("keys", "frequency"),
  .wt = NULL,
  .wt_type = c("frequency", "analytic"),
  .drop = TRUE,
  .missing = TRUE
) {
  if (!missing(.drop)) {
    check_bool(.drop)
  }
  check_bool(.desc)
  .group_order <- rlang::arg_match(.group_order)
  if (!is.data.frame(.data)) {
    .data <- tab_vector_data(.data, ..., .by = {{ .by }})
  }
  template <- .data
  .data <- aggregation_working_data(
    .data,
    override_groups = !rlang::quo_is_null(rlang::enquo(.by))
  )
  # Identify group variables
  by <- rlang::enquo(.by)
  group_vars <- extract_group_var(
    if (rlang::quo_is_null(by)) .data else dplyr::ungroup(.data),
    by
  )
  .data <- dplyr::ungroup(.data)
  .wt_type <- rlang::arg_match(.wt_type)
  weighted <- weights_prepare(.data, rlang::enquo(.wt), .wt_type)
  .data <- weights_drop_column(
    weighted$data,
    weighted$column,
    !missing(...),
    group_vars
  )

  .type <- rlang::arg_match(.type)
  keys <- dplyr::select(dplyr::ungroup(.data), tidyselect::all_of(group_vars))
  values <- tab_prepare_data(.data, ..., group_vars = group_vars)
  .data <- dplyr::bind_cols(keys, values)
  old_names <- names(.data)
  .data <- tab_rename_reserved(.data, "fre1()", group_vars)
  group_vars <- names(.data)[match(group_vars, old_names)]
  check_bool(.missing)
  tab_inform_no_variables(.data, group_vars)

  error_call <- rlang::current_env()
  out <- lapply(.data[setdiff(names(.data), group_vars)], function(value) {
    dplyr::bind_cols(.data[group_vars], tibble::tibble(value = value)) |>
      tab_data(
        group_vars,
        .desc,
        weights = weighted$weights,
        total = TRUE,
        group_order = .group_order,
        drop = .drop,
        include_missing = .missing,
        weight_type = .wt_type,
        call = error_call
      ) |>
      dplyr::select(-"...any_miss")
  })

  if (length(out) == 0L && .type[1] == "tibble") {
    return(table_restore(
      dplyr::bind_cols(
        .data[0L, group_vars, drop = FALSE],
        append_tab_list(out)
      ),
      template,
      "tibble"
    ))
  }

  if (.type[1] == "flextable") {
    out <- out |>
      append_tab_list(blank_row = TRUE) |>
      dplyr::slice(-dplyr::n()) |>
      result_to_flextable(group_vars, fre1 = TRUE, call = error_call)
  } else if (.type[1] == "tibble") {
    out <- append_tab_list(
      out,
      blank_row = FALSE
    )
  }

  # Output
  if (.type == "flextable") {
    out
  } else {
    table_restore(out, template, if (.type == "list") "auto" else .type)
  }
}


# One-way and grouping controls would otherwise be read as data expressions.
reject_cross_controls <- function(
  ...,
  function_name,
  call = rlang::caller_env()
) {
  supplied <- intersect(c(".desc", ".group_order"), ...names())
  if (length(supplied)) {
    cli::cli_abort(
      c(
        "{.arg {supplied[[1L]]}} is not supported by {.code {function_name}}; cross-tabulations keep categories in value order.",
        i = "Use {.fn tab} or {.fn fre} to order categories by frequency."
      ),
      call = call
    )
  }
}

# Atomic vectors become a one-column tibble named `value`.
tab_vector_data <- function(.data, ..., .by = NULL) {
  # Dots hold user selections, so report errors through the caller's frame.
  rlang::local_error_call(rlang::caller_env())
  if (!is.atomic(.data) || is.null(.data) || !is.null(dim(.data))) {
    stop_input_type(.data, "a data frame or an atomic vector")
  }
  if (!missing(...)) {
    cli::cli_abort("For vector input, omit selectors in {.arg ...}.")
  }
  if (!rlang::quo_is_null(rlang::enquo(.by))) {
    cli::cli_abort("For vector input, omit {.arg .by}.")
  }
  # tibble() reads `.data` as its data pronoun, so bind the vector first.
  value <- .data
  tibble::tibble(value = value)
}
