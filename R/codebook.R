#' Inspect a dataset's codebook
#'
#' Inspect the types, observed counts, distinct observed values, and variable
#' labels of a dataset or selected columns.
#'
#' @param .detail If `TRUE`, add statistics that suit each variable's type, as
#'   described under Detailed statistics. Defaults to `FALSE`.
#' @param .data A data frame, tibble, or data.table.
#' @param ... <[`tidy-select`][dplyr_tidy_select]> or
#'   <[`data-masking`][args_data_masking]> Columns to select or compute with
#'   [select_or_transmute()]. Existing columns, selection helpers, and named
#'   expressions can be mixed. Omit to include all columns.
#'
#' @returns An ungrouped table with one row per selected variable, in selection
#'   order, with `variable`, `type`, `n` (observed values), `miss_n`,
#'   `miss_pct` (0–100), and `unique` (distinct observed values). A `label`
#'   column is included when labels are available. `.detail = TRUE` adds typed
#'   statistic columns after `unique`. The missing percentage is `NA` for zero
#'   rows. Empty or entirely missing columns have zero counts; selecting no
#'   columns returns zero rows with the same schema. The input's data.frame,
#'   tibble, or data.table container and
#'   supported preview settings are preserved; other subclasses are not
#'   reconstructed.
#'
#' @details
#' The default is a short table that is easy to filter and join, similar to
#' Stata's `codebook, compact`. Use `.detail = TRUE` for statistics closer to
#' Stata's full `codebook`.
#'
#' **Counting**
#'
#' * Counts ignore existing groups. Data are ungrouped before selection, so
#'   grouping columns can be omitted. The input data remain unchanged.
#' * Missing values, including empty strings, `NaN`, tagged missing values, and SPSS
#'   user-missing values, are excluded.
#' * List columns count distinct elements without flattening; `NULL` and empty
#'   elements are included. Matrix and nested data-frame columns count complete
#'   rows, excluding rows with missing cells.
#'
#' **Labels and types**
#'
#' * Variable labels come from the `label` attribute, not value labels.
#'   Unlabelled variables receive `NA` when a label column is present.
#' * Units are appended to `type` when available.
#'
#' **Detailed statistics**
#'
#' With `.detail = TRUE`, each statistic has its own typed column, and columns
#' for variable types that do not occur are omitted. A statistic that does not
#' apply to a variable is `NA`. All statistics exclude missing observations.
#'
#' * Numeric variables: `mean`, `sd`, `min`, `median` and `max`.
#' * Factors, haven-labelled variables and strings: the most frequent value
#'   (`top`) and its count (`top_n`). Ties use the first value in category
#'   order.
#' * Strings: the number of empty strings (`empty`), and the shortest and
#'   longest observed length (`min_length`, `max_length`).
#' * Logical variables: counts and percentages of observed rows (`true_n`,
#'   `false_n`, `true_pct`, `false_pct`).
#' * Dates and datetimes: separate ranges (`date_min`, `date_max`,
#'   `datetime_min`, `datetime_max`). Datetimes display in the
#'   time zone of the data, or in UTC when the variables use different zones.
#'
#' Other types show only the standard columns.
#'
#' **Parallel processing**
#'
#' Wide integer data can use OpenMP when available. The default uses one
#' thread; `options(tidystata.threads)` accepts whole numbers from one through
#' six, as described in [summ()]. Invalid settings use one thread with a
#' warning once per session.
#'
#' @name codebook
#' @seealso [ds()], [variables()], [browse()]
#'
#' @examples
#' # All variables
#' codebook(lifeexp)
#'
#' # Add statistics for each variable's type
#' codebook(lifeexp, .detail = TRUE)
#'
#' # Selected variables
#' codebook(lifeexp, 1:4)
#'
#' codebook(lifeexp, where(is.numeric))
#'
#' # Inspect an existing column alongside a computed column
#' codebook(lifeexp, country, gnppc_thousands = gnppc / 1000)
#'
#' starwars <- dplyr::starwars
#' codebook(starwars, films:starships)
#'
#' codebook(starwars, ends_with("color"))
#' @family inspection functions
#' @export
codebook <- function(.data, ..., .detail = FALSE) {
  if (!missing(.detail)) {
    check_bool(.detail)
  }
  check_data_frame(.data)
  template <- .data
  .data <- table_working_data(.data)
  .data <- dplyr::ungroup(.data)
  if (!missing(...)) {
    .data <- select_or_transmute(.data, ...)
  }
  # A noLD build of base R accumulates SD in double. Keep the native count
  # batch and use the same numeric calculations as for narrow data.
  full <- .detail && isTRUE(.Machine$sizeof.longdouble > 0)
  batch <- codebook_batch(.data, full)
  out <- codebook_table(.data, batch)
  if (.detail && ncol(.data)) {
    out <- dplyr::bind_cols(out, codebook_stats(.data, if (full) batch))
  }
  table_restore(out, template)
}

codebook_batch <- function(data, full) {
  vctrs::vec_as_names(names(data), repair = "check_unique")
  if (length(data) < 256L || nrow(data) > 4096L) {
    return(NULL)
  }
  index <- which(vapply(
    data,
    function(x) {
      typeof(x) == "integer" && !is.object(x) && is.null(dim(x))
    },
    logical(1)
  ))
  if (!length(index)) {
    return(NULL)
  }
  list(index = index, values = integer_profiles(data[index], full))
}

codebook_table <- function(.data, batch) {
  if (ncol(.data) == 0L) {
    return(tibble::tibble(
      variable = character(),
      type = character(),
      n = integer(),
      miss_n = integer(),
      miss_pct = double(),
      unique = integer()
    ))
  }

  # Collect scalar metadata first, then construct the result once.
  index <- batch$index
  other <- if (is.null(batch)) {
    seq_along(.data)
  } else {
    setdiff(seq_along(.data), index)
  }
  rows <- lapply(if (is.null(batch)) .data else .data[other], codebook_var)
  column <- function(name, initial, computed = NULL) {
    out <- rep(initial, length(.data))
    if (length(index) && !is.null(computed)) {
      out[index] <- computed
    }
    if (length(other)) {
      out[other] <- unlist(lapply(rows, `[[`, name), use.names = FALSE)
    }
    out
  }
  type <- column("type", "integer")
  unit <- column("unit", NA_character_)
  measured <- !is.na(unit)
  type[measured] <- paste0(type[measured], " [", unit[measured], "]")
  variables <- names(.data)
  size <- nrow(.data)
  n <- column("n", 0L, batch$values[[1L]])
  miss_n <- size - n
  out <- tibble::tibble(
    variable = variables,
    type = type,
    n = n,
    miss_n = miss_n,
    miss_pct = if (size) miss_n / size * 100 else NA_real_,
    unique = column("unique", 0L, batch$values[[2L]])
  )
  labels <- variable_labels(.data)
  if (any(!is.na(labels))) {
    out$label <- unname(labels[out$variable])
    out <- dplyr::relocate(out, "label", .after = "variable")
  }

  out
}

codebook_var <- function(var) {
  observed <- if (is.null(dim(var))) {
    if (is.character(var) || is.factor(var)) {
      !stata_missing(var)
    } else {
      !is.na(var)
    }
  } else {
    rowSums(is.na(var)) == 0L
  }
  values <- vctrs::vec_slice(var, observed)
  list(
    type = var_type(var),
    unit = var_unit(var),
    n = sum(observed),
    unique = vctrs::vec_unique_count(values)
  )
}
