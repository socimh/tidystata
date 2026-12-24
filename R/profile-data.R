#' Profile mixed columns without treating categories as measurements
#'
#' Add type-specific statistics to the detailed [codebook()] of a dataset.
#'
#' @inheritParams codebook
#' @returns An ungrouped table with one row per selected variable, retaining
#'   the usual input table class. Each statistic has its own typed column.
#'   Inapplicable and undefined statistics are missing. Variable labels appear
#'   when available.
#'
#' @details Groups are ignored. All statistics exclude missing observations.
#'   Numeric variables show the mean, sample standard deviation, minimum,
#'   median and maximum. Factors, haven-labelled variables and strings show
#'   the most frequent observed value and its count. Ties use the first value
#'   in category order. Codes are counted before decoding labels.
#'   Strings report the empty count separately. Lengths and frequencies
#' exclude empty strings.
#'   Logical percentages use observed rows on a 0–100 scale.
#'   Dates and datetimes have separate range columns. Datetimes display in UTC.
#'   Other types retain their codebook statistics only.
#'   Wide integer data follow `options(tidystata.threads)`, as in [codebook()].
#'
#' @examples
#' profile_data(lifeexp)
#'
#' profile_data(lifeexp, country, high = lexp >= 70)
#' @family inspection functions
#' @export
profile_data <- function(.data, ...) {
  check_data_frame(.data)
  data <- dplyr::ungroup(table_working_data(.data))
  if (!missing(...)) {
    data <- select_or_transmute(data, ...)
  }
  # A noLD build of base R accumulates SD in double. Keep the native count
  # batch and use the same numeric calculations as the narrow profile.
  native_numeric <- isTRUE(.Machine$sizeof.longdouble > 0)
  batch <- codebook_batch(data, native_numeric)
  meta <- codebook_table(data, TRUE, batch)
  schema <- tibble::tibble(
    mean = double(),
    sd = double(),
    min = double(),
    median = double(),
    max = double(),
    top = character(),
    top_n = integer(),
    empty = integer(),
    min_length = integer(),
    max_length = integer(),
    true_n = integer(),
    false_n = integer(),
    true_pct = double(),
    false_pct = double(),
    date_min = as.Date(character()),
    date_max = as.Date(character()),
    datetime_min = as.POSIXct(character(), tz = "UTC"),
    datetime_max = as.POSIXct(character(), tz = "UTC")
  )
  # For short survey columns, constructing thousands of single-row tibbles
  # costs more than computing the statistics. Fill the typed schema directly.
  if (length(data) >= 256L && nrow(data) <= 4096L) {
    stats <- profile_wide(data, schema, if (native_numeric) batch else NULL)
  } else {
    rows <- unname(lapply(data, profile_variable))
    stats <- vctrs::vec_rbind(!!!rows, .ptype = schema)
  }
  table_restore(dplyr::bind_cols(meta, stats), .data)
}

profile_wide <- function(data, schema, batch) {
  out <- vctrs::vec_init(schema, length(data))
  fields <- c("mean", "sd", "min", "median", "max")
  if (!is.null(batch)) {
    for (j in seq_along(fields)) {
      out[[fields[j]]][batch$index] <- batch$values[[j + 2L]]
    }
  }
  plain <- vapply(
    data,
    function(x) {
      !is.object(x) &&
        is.null(dim(x)) &&
        typeof(x) %in% c("integer", "double", "character", "logical")
    },
    logical(1)
  )
  special <- which(!plain)
  if (length(special)) {
    rows <- unname(lapply(data[special], profile_variable))
    out <- vctrs::vec_assign(
      out,
      special,
      vctrs::vec_rbind(!!!rows, .ptype = schema)
    )
  }
  numeric <- setdiff(
    which(plain & vapply(data, is.numeric, logical(1))),
    batch$index
  )
  if (length(numeric)) {
    values <- vapply(
      data[numeric],
      function(x) {
        keep <- which(!is.na(x))
        if (!length(keep)) {
          return(rep(NA_real_, 5L))
        }
        y <- x[keep]
        c(mean(y), stats::sd(y), min(y), stats::median(y), max(y))
      },
      double(5L),
      USE.NAMES = FALSE
    )
    for (j in seq_along(fields)) {
      out[[fields[j]]][numeric] <- values[j, ]
    }
  }
  other <- setdiff(which(plain), c(batch$index, numeric))
  if (length(other)) {
    rows <- lapply(data[other], profile_variable, compact = TRUE)
    for (name in c(
      "top",
      "top_n",
      "empty",
      "min_length",
      "max_length",
      "true_n",
      "false_n",
      "true_pct",
      "false_pct"
    )) {
      missing <- out[[name]][1L]
      out[[name]][other] <- vapply(
        rows,
        function(row) {
          if (is.null(row[[name]])) missing else row[[name]]
        },
        missing,
        USE.NAMES = FALSE
      )
    }
  }
  out
}

profile_variable <- function(x, compact = FALSE) {
  out <- if (compact) list() else tibble::new_tibble(list(), nrow = 1L)
  if (!is.null(dim(x)) || (is.list(x) && !inherits(x, "POSIXt"))) {
    return(out)
  }
  values <- vctrs::vec_slice(x, !stata_missing(x))
  n <- length(values)
  if (inherits(x, "Date")) {
    if (n) {
      out$date_min <- min(values)
      out$date_max <- max(values)
    }
  } else if (inherits(x, "POSIXt")) {
    if (n) {
      out$datetime_min <- as.POSIXct(min(values))
      out$datetime_max <- as.POSIXct(max(values))
    }
  } else if (is.factor(x) || inherits(x, "haven_labelled") || is.character(x)) {
    if (n) {
      table <- if (compact) {
        tibble::new_tibble(list(value = values))
      } else {
        tibble::tibble(value = values)
      }
      counts <- aggregation_counts(table, NULL)
      i <- which.max(counts$n)
      top <- counts$value[i]
      out$top <- number_display(top, as.character(decode(top)))
      out$top_n <- counts$n[i]
    }
    if (is.character(x)) {
      sizes <- nchar(vctrs::vec_data(values))
      out$empty <- sum(vctrs::vec_data(x) %in% "")
      if (n) {
        out$min_length <- min(sizes)
        out$max_length <- max(sizes)
      }
    }
  } else if (is.logical(x)) {
    out$true_n <- sum(values)
    out$false_n <- n - out$true_n
    if (n) {
      out$true_pct <- out$true_n / n * 100
      out$false_pct <- out$false_n / n * 100
    }
  } else if (n && is.numeric(x) && !is.object(x)) {
    out$mean <- mean(values)
    out$sd <- stats::sd(values)
    out$min <- min(values)
    out$median <- stats::median(values)
    out$max <- max(values)
  }
  out
}
