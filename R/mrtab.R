#' Tabulate multiple-response indicators
#'
#' Compare the percentage of respondents selecting each option with its
#' percentage of all selections. Each row is one questionnaire.
#'
#' @inheritParams tab
#' @param .data A data frame, tibble or data.table with one row per respondent.
#' @param .include Count people with observed items but no selections as
#'   respondents. Defaults to `FALSE`, matching Stata's community command
#'   `mrtab` 2.20. Use `TRUE` for its `include` option.
#' @param .wt_type Frequency weights must be whole numbers. Analytic weights are
#'   normalized to the number of included respondents per group.
#' @param ... Select numeric 0/1 or logical indicators. Omit for all columns
#'   except grouping keys and the weight column. Named expressions are allowed.
#' @param .by Optional grouping columns. Overrides existing groups.
#'
#' @returns An ungrouped table with one row per group and option. Group keys
#'   precede `variable`, optional variable `label`, selection count `n`,
#'   `respondents`, `responses`, `respondent_pct`, `response_pct` and `miss_n`.
#'   Percentages use the 0–100 scale and are missing for zero denominators.
#'   The usual input table class is retained where supported.
#'
#' @details By default, a respondent needs at least one selection.
#'   Completely unanswered questionnaires
#'   are excluded. Unknown items contribute no selection and appear in the
#'   unweighted `miss_n` among included respondents. SPSS user missings count
#'   as unknown. Analytic weights normalize over included respondents by group.
#'   Respondent percentages can sum above 100. Response percentages sum to
#'   100 when there are selections.
#'
#' @examples
#' d <- data.frame(bus = c(1, 0, 1), walk = c(1, 1, 0), site = c(1, 1, 2))
#' mrtab(d, bus:walk)
#'
#' mrtab(d, bus:walk, .by = site)
#' @family tabulation functions
#' @export
mrtab <- function(
  .data,
  ...,
  .by = NULL,
  .wt = NULL,
  .wt_type = c("frequency", "analytic"),
  .include = FALSE
) {
  check_data_frame(.data)
  template <- .data
  by <- rlang::enquo(.by)
  data <- aggregation_working_data(
    .data,
    override_groups = !rlang::quo_is_null(by)
  )
  keys <- extract_group_var(
    if (rlang::quo_is_null(by)) data else dplyr::ungroup(data),
    by
  )
  .wt_type <- rlang::arg_match(.wt_type)
  weighted <- weights_prepare(dplyr::ungroup(data), rlang::enquo(.wt), .wt_type)
  data <- weights_drop_column(
    weighted$data,
    weighted$column,
    !missing(...),
    keys
  )
  items <- remove_group_vars(data, ..., group_vars = keys)
  if (!length(items)) {
    cli::cli_abort("Select at least one binary indicator.")
  }
  labels <- variable_labels(items)
  values <- lapply(names(items), function(name) {
    x <- items[[name]]
    if (
      inherits(x, "haven_labelled") && typeof(x) %in% c("integer", "double")
    ) {
      x <- labelled_numeric(x)
    }
    if (
      !is.null(dim(x)) ||
        is.object(x) ||
        !(is.logical(x) || is.numeric(x)) ||
        any(!is.na(x) & x != 0 & x != 1)
    ) {
      cli::cli_abort(
        "Indicator {.var {name}} must contain only 0, 1, logical or missing values."
      )
    }
    x
  })
  check_bool(.include)
  included <- Reduce(
    `|`,
    lapply(values, function(x) {
      if (.include) !is.na(x) else !is.na(x) & x == 1
    })
  )
  groups <- group_locations(data, keys)
  locs <- lapply(groups$locs, function(i) i[included[i]])
  weights <- weighted$weights
  if (!is.null(weights) && .wt_type == "analytic") {
    weights[included] <- weights_scale(
      weights[included],
      vctrs::vec_slice(data[keys], included),
      keys,
      .wt_type
    )
  }
  width <- length(values)
  index <- rep(seq_along(locs), each = width)
  out <- vctrs::vec_slice(groups$keys, index)
  stats <- tibble::tibble(variable = rep(names(items), length(locs)))
  if (any(!is.na(labels))) {
    stats$label <- rep(unname(labels[names(items)]), length(locs))
  }
  n <- missing <- integer(length(index))
  respondents <- responses <- integer(length(locs))
  for (i in seq_along(locs)) {
    rows <- locs[[i]]
    pos <- (i - 1L) * width + seq_len(width)
    w <- weights[rows]
    respondents[i] <- if (is.null(w)) length(rows) else sum(w)
    for (j in seq_along(values)) {
      x <- values[[j]][rows]
      missing[pos[j]] <- sum(is.na(x))
      n[pos[j]] <- if (is.null(w)) {
        sum(x == 1, na.rm = TRUE)
      } else {
        sum(w[which(x == 1)])
      }
    }
    responses[i] <- sum(n[pos])
  }
  stats$n <- n
  stats$respondents <- respondents[index]
  stats$responses <- responses[index]
  stats$respondent_pct <- n /
    replace(stats$respondents, stats$respondents == 0, NA_real_) *
    100
  stats$response_pct <- n /
    replace(stats$responses, stats$responses == 0, NA_real_) *
    100
  stats$miss_n <- missing
  clash <- intersect(keys, names(stats))
  if (length(clash)) {
    cli::cli_abort(
      "Grouping column {.var {clash[[1L]]}} clashes with a result column; rename it first."
    )
  }
  table_restore(
    dplyr::bind_cols(out, stats, .name_repair = "check_unique"),
    template
  )
}
