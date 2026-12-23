#' Inspect a dataset's codebook
#'
#' Inspect the types, observed counts, distinct observed values, and variable
#' labels of a dataset or selected columns.
#'
#' @param .detail Include `miss_n` and `miss_pct` (0–100) before `unique`.
#'   Defaults to `TRUE`.
#'   The percentage is missing for zero rows.
#' @param .data A data frame, tibble, or data.table.
#' @param ... <[`tidy-select`][dplyr_tidy_select]> or
#'   <[`data-masking`][args_data_masking]> Columns to select or compute with
#'   [select_or_transmute()]. Existing columns, selection helpers, and named
#'   expressions can be mixed. Omit to include all columns.
#'
#' @returns An ungrouped table with one row per selected variable, in selection
#'   order, with `variable`, `type`, `n` (observed values), `miss_n`,
#'   `miss_pct`, and `unique` (distinct observed values). A `label` column is included when labels are
#'   available. Empty or entirely missing columns have zero counts; selecting no
#'   columns returns zero rows with the same schema. The input's data.frame,
#'   tibble, or data.table container and
#'   supported preview settings are preserved; other subclasses are not
#'   reconstructed.
#'
#' @details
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
#' codebook(lifeexp, .detail = FALSE)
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
codebook <- function(.data, ..., .detail = TRUE) {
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
  batch <- codebook_batch(.data, FALSE)
  table_restore(codebook_table(.data, .detail, batch), template)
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

codebook_table <- function(.data, .detail, batch) {
  if (ncol(.data) == 0L) {
    out <- tibble::tibble(
      variable = character(),
      type = character(),
      n = integer()
    )
    if (.detail) {
      out$miss_n <- integer()
      out$miss_pct <- double()
    }
    out$unique <- integer()
    return(out)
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
  out <- tibble::tibble(
    variable = variables,
    type = type,
    n = column("n", 0L, batch$values[[1L]]),
    unique = column("unique", 0L, batch$values[[2L]])
  )

  if (.detail) {
    size <- nrow(.data)
    out$miss_n <- size - out$n
    out$miss_pct <- if (size) out$miss_n / size * 100 else NA_real_
    out <- dplyr::relocate(out, "miss_n", "miss_pct", .before = "unique")
  }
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
