# Helper functions for tab() and fre() families
tab_ungroup <- function(.data) {
  if (dplyr::is_grouped_df(.data)) {
    cli::cli_inform("Ungrouping the data.")
    .data <- dplyr::ungroup(.data)
  }
  .data
}

tab_reserved <- c(
  "n",
  "percent",
  "cum",
  "valid",
  "valid_cum",
  "...any_miss",
  "...valid_sum",
  "...tmp"
)

tab_rename_reserved <- function(
  .data,
  function_name,
  candidates = names(.data),
  call = rlang::caller_env()
) {
  invalid_names <- tab_reserved
  if (function_name %in% c("tab1()", "fre1()")) {
    invalid_names <- c(invalid_names, "value", "variable")
  }

  if (
    function_name %in%
      c("tab()", "tab1()")
  ) {
    invalid_names <- invalid_names
  } else if (
    function_name %in%
      c("fre()", "fre1()", "tab2()")
  ) {
    invalid_names <- c(invalid_names, "total")
  } else {
    cli::cli_abort("Invalid function name.", .internal = TRUE)
  }

  detected_names <- intersect(candidates, invalid_names)
  if (length(detected_names) == 0L) {
    return(.data)
  }
  reserved_name_inform(
    detected_names,
    paste0(".", detected_names),
    function_name
  )

  tryCatch(
    dplyr::rename_with(
      .data,
      ~ paste0(".", .x),
      tidyselect::all_of(detected_names)
    ),
    error = function(e) {
      cli::cli_abort("The new name is also taken. Rename fails.", call = call)
    }
  )
}

# Shared wording for input columns renamed to avoid output-column collisions.
reserved_name_inform <- function(old, new, function_name, what = NULL) {
  quote <- function(x) paste0("`", x, "`", collapse = ", ")
  renamed <- paste0(if (is.null(what)) "" else paste0(what, " "), quote(old))
  replacement <- quote(new)
  uses <- if (length(old) == 1L) quote(old) else "these names"
  columns <- if (length(old) == 1L) "column" else "columns"
  cli::cli_inform(c(
    "{renamed} renamed to {replacement} because {.code {function_name}} output uses {uses}.",
    i = "Rename the input {columns} before calling {.code {function_name}} to choose another name."
  ))
}

tab2_check_vars <- function(.data, call = rlang::caller_env()) {
  if (ncol(.data) < 2) {
    cli::cli_abort(
      c(
        "Only 1 variable is input.",
        i = "Provide two variables for cross-tabulation, or more for every pairwise table."
      ),
      call = call
    )
  }
}

tab_prepare_data <- function(.data, ..., group_vars = character(0)) {
  .data <- dplyr::ungroup(.data)
  if (length(group_vars) > 0) {
    out <- .data |>
      remove_group_vars(..., group_vars = group_vars)
  } else {
    if (!missing(...)) {
      .data <- select_or_transmute(.data, ...)
    }
    out <- .data |>
      dplyr::ungroup()
  }
  out
}

# Grouping columns are never tabulated, so selecting only them leaves nothing.
tab_inform_no_variables <- function(data, group_vars) {
  if (length(group_vars) && !length(setdiff(names(data), group_vars))) {
    cli::cli_inform(c(
      "No variables to tabulate besides the grouping column{?s} {.var {group_vars}}.",
      i = "To tabulate {cli::qty(group_vars)}{?it/them}, leave {?it/them} out of the grouping."
    ))
  }
}

tab_counts <- function(data, weights) {
  # Use the same native ordering as dplyr grouping, without per-category masks.
  # Keep dplyr's option validation and legacy locale behavior when configured.
  legacy <- getOption("dplyr.legacy_locale")
  tagged <- !is.null(legacy) && tab_has_tags(data)
  if (is.null(legacy) || tagged) {
    out <- tibble::as_tibble(aggregation_counts(data, weights))
    if (tagged) {
      out <- dplyr::arrange(out, dplyr::across(-"n"))
    }
  } else if (is.null(weights)) {
    out <- dplyr::count(data, dplyr::across(dplyr::everything()))
  } else {
    data$...wt <- weights
    out <- dplyr::count(
      data,
      dplyr::across(-"...wt"),
      wt = .data$...wt
    )
  }

  out
}

tab_has_tags <- function(data) {
  any(vapply(
    data,
    function(x) is.double(x) && anyNA(x) && any(haven::is_tagged_na(x)),
    logical(1)
  ))
}

# Expand declared axes against observed combinations of all other keys.
tab_expand <- function(counts, measured) {
  keys <- counts[setdiff(names(counts), "n")]
  declared <- measured[vapply(
    keys[measured],
    function(x) {
      is.factor(x) || inherits(x, "haven_labelled")
    },
    logical(1)
  )]
  if (!length(declared)) {
    return(counts)
  }

  fixed <- setdiff(names(keys), declared)
  grid <- if (length(fixed)) {
    observed <- keys[fixed]
    vctrs::vec_slice(observed, vctrs::vec_unique_loc(stata_keys(observed)))
  } else {
    tibble::new_tibble(list(), nrow = 1L)
  }
  for (name in declared) {
    x <- keys[[name]]
    values <- if (is.factor(x)) {
      vctrs::vec_restore(seq_along(levels(x)), x)
    } else {
      codes <- attr(x, "labels", exact = TRUE)
      if (is.null(codes)) x[0] else vctrs::vec_restore(unname(codes), x)
    }
    values <- vctrs::vec_c(values[!stata_missing(values)], x)
    values <- vctrs::vec_slice(values, vctrs::vec_unique_loc(stata_key(values)))
    if (nrow(grid) * as.double(length(values)) > 1e6) {
      cli::cli_abort(
        "Category expansion exceeds one million cells. Select fewer variables or use {.arg .drop = TRUE}."
      )
    }
    size <- nrow(grid)
    grid <- vctrs::vec_rep_each(grid, length(values))
    grid[[name]] <- vctrs::vec_rep(values, size)
  }
  grid <- grid[names(keys)]
  grid <- vctrs::vec_slice(grid, vctrs::vec_order(stata_keys(grid)))
  index <- vctrs::vec_match(stata_keys(grid), stata_keys(keys))
  # Never invent missing responses when expanding declared categories.
  synthetic <- is.na(index) &
    Reduce(`|`, lapply(grid[declared], stata_missing))
  if (any(synthetic)) {
    grid <- vctrs::vec_slice(grid, !synthetic)
    index <- index[!synthetic]
  }
  grid$n <- counts$n[index]
  grid$n[is.na(index)] <- 0L
  grid
}

# Determine the eligible sample separately for each variable or pair.
tab_sample <- function(
  data,
  group_vars,
  weights,
  include_missing,
  weight_type
) {
  if (!include_missing) {
    excluded <- NULL
    for (name in setdiff(names(data), group_vars)) {
      x <- data[[name]]
      if (is.list(x)) {
        next
      }
      if (
        !is.character(x) &&
          !is.factor(x) &&
          !inherits(x, "haven_labelled_spss") &&
          !anyNA(x)
      ) {
        next
      }
      missing <- stata_missing(x)
      if (any(missing)) {
        excluded <- if (is.null(excluded)) missing else excluded | missing
      }
    }
    if (!is.null(excluded)) {
      keep <- which(!excluded)
      data <- vctrs::vec_slice(data, keep)
      if (!is.null(weights)) weights <- weights[keep]
    }
  }
  weights <- weights_scale(weights, data, group_vars, weight_type)
  list(data = data, weights = weights)
}

# Value labels name tagged missings; unlabelled tags display as ".a".
tab_display <- function(x, text) {
  text <- number_display(x, text)
  if (is.double(x) && anyNA(x)) {
    tag <- haven::na_tag(x)
    tagged <- !is.na(tag) & is.na(text)
    text[tagged] <- paste0(".", tag[tagged])
  }
  text
}

# A bare selection already identifies the columns. For simple frequency
# tables avoid slicing and reconstructing the input frame for each item.
tab_selected_integers <- function(data, selection, weights, separate) {
  group <- selection$group
  vars <- selection$vars
  if (
    length(group) > 1L ||
      !length(vars) ||
      (!separate && length(vars) != 1L) ||
      any(c(group, vars) %in% tab_reserved) ||
      (separate && any(group %in% c("value", "variable"))) ||
      length(attributes(data)) != 3L ||
      !is.null(getOption("dplyr.legacy_locale"))
  ) {
    return(NULL)
  }
  columns <- unclass(data)[c(group, vars)]
  if (
    !all(vapply(
      columns,
      function(x) is.integer(x) && is.null(attributes(x)),
      logical(1)
    ))
  ) {
    return(NULL)
  }
  make_table <- function(selected) {
    out <- tab_integer_table(selected, group, weights)
    if (!is.null(out) && !inherits(data, "tbl_df")) {
      class(out) <- "data.frame"
    }
    out
  }
  if (!separate) {
    return(make_table(columns))
  }
  keys <- columns[group]
  tables <- lapply(vars, function(name) {
    make_table(c(keys, list(value = columns[[name]])))
  })
  if (any(vapply(tables, is.null, logical(1)))) {
    return(NULL)
  }
  stats::setNames(tables, vars)
}

# Keep short integer tables in vectors until the result is assembled. The
# general path handles labelled columns, sparse ranges and custom ordering.
tab_integer_table <- function(data, group_vars, weights) {
  grouped <- length(group_vars) == 1L
  first <- data[[1L]]
  range <- tab_integer_range(first)
  if (is.null(range)) {
    return(NULL)
  }
  second <- if (grouped) data[[2L]]
  other <- if (grouped) tab_integer_range(second) else integer()
  if (is.null(other)) {
    return(NULL)
  }
  counts <- tab_count_dense(
    first,
    range,
    second,
    other,
    integer(),
    weights,
    TRUE
  )
  if (is.null(counts)) {
    return(NULL)
  }
  columns <- data
  columns[[1L]] <- first[counts[[1L]]]
  if (grouped) {
    columns[[2L]] <- second[counts[[1L]]]
  }
  missing <- is.na(columns[[length(columns)]])
  if (!grouped && is.null(weights)) {
    n <- counts[[2L]]
    percent <- n / length(first) * 100
    valid <- n / sum(n[!missing]) * 100
    valid[missing] <- NA_real_
    return(tibble::new_tibble(c(
      columns,
      list(
        n = n,
        percent = percent,
        cum = cumsum(percent),
        valid = valid,
        valid_cum = cumsum(valid)
      )
    )))
  }
  locs <- if (grouped) {
    vctrs::vec_group_loc(columns[[1L]])$loc
  } else {
    list(seq_along(counts[[2L]]))
  }
  columns$n <- counts[[2L]]
  shares <- aggregation_percentages(columns$n, missing, locs, contiguous = TRUE)
  tibble::new_tibble(c(columns, shares))
}

tab_data <- function(
  .data,
  group_vars = character(0),
  .desc = FALSE,
  weights = NULL,
  total = FALSE,
  group_order = "keys",
  drop = TRUE,
  include_missing = FALSE,
  weight_type = "frequency",
  call = rlang::caller_env()
) {
  if (any(vapply(.data, function(x) !is.null(dim(x)), logical(1)))) {
    cli::cli_abort(
      "Matrix columns are not supported in tabulation.",
      call = call
    )
  }
  # Plain frames with validated names need no column conversion.
  .data <- if (
    identical(class(.data), "data.frame") &&
      length(attributes(.data)) == 3L &&
      !anyDuplicated(names(.data)) &&
      all(nzchar(names(.data), keepNA = FALSE))
  ) {
    tibble::new_tibble(as.list(.data), nrow = nrow(.data))
  } else {
    tibble::as_tibble(.data)
  }
  if (length(setdiff(names(.data), group_vars)) == 0L) {
    return(dplyr::bind_cols(
      .data[0L, group_vars, drop = FALSE],
      tibble::tibble(
        n = if (is.null(weights)) integer() else double(),
        percent = double(),
        cum = double(),
        valid = double(),
        valid_cum = double(),
        ...any_miss = logical()
      )
    ))
  }
  measured <- setdiff(names(.data), group_vars)
  sample <- tab_sample(.data, group_vars, weights, include_missing, weight_type)
  .data <- sample$data
  weights <- sample$weights
  # With a single plain category the sorted counts already put missing
  # values last within each key. Classed vectors can define other missings.
  plain <- length(measured) == 1L &&
    is.null(getOption("dplyr.legacy_locale")) &&
    identical(names(.data), c(group_vars, measured)) &&
    all(vapply(
      .data,
      function(x) {
        (!is.object(x) &&
          typeof(x) %in% c("logical", "integer", "character")) ||
          identical(class(x), "factor") ||
          identical(class(x), c("ordered", "factor"))
      },
      logical(1)
    ))
  # The count columns are already ordered. Assemble the tibble once.
  if (drop && plain && !.desc && !total && group_order == "keys") {
    counts <- aggregation_counts(.data, weights)
    missing <- stata_missing(counts[[measured]])
    locs <- if (length(group_vars)) {
      vctrs::vec_group_loc(vctrs::new_data_frame(counts[group_vars]))$loc
    } else {
      list(seq_along(counts$n))
    }
    percentages <- aggregation_percentages(
      counts$n,
      missing,
      locs,
      contiguous = TRUE
    )
    # List concatenation would drop dataset labels and notes from the keys.
    counts[names(percentages)] <- percentages
    return(tibble::new_tibble(counts))
  }
  out <- tab_counts(.data, weights)
  if (!drop) {
    out <- tab_expand(out, measured)
  }
  out$...any_miss <- if (plain) {
    stata_missing(out[[measured]])
  } else {
    Reduce(
      `|`,
      lapply(out[measured], function(x) {
        if (is.list(x)) is.na(x) else stata_missing(x)
      })
    )
  }

  sort_by <- rlang::syms(group_vars)
  if (tab_has_tags(out[group_vars])) {
    groups <- stata_groups(out[group_vars], sorted = TRUE)
    sort_by <- list(aggregation_group_id(groups, nrow(out)))
  }
  # Issue 2.3: sort within each group - non-missing first, then missing
  # Issue 2.5: .desc sorts non-NA rows by -n descending, then NA rows after
  if (.desc) {
    out <- out |>
      dplyr::arrange(
        !!!sort_by,
        .data$...any_miss,
        dplyr::desc(.data$n)
      )
  } else if (!plain) {
    missing_last <- out$...any_miss
    if (length(measured) == 1L) {
      category <- out[[measured]]
      if (is.character(category) || is.factor(category)) {
        missing_last <- missing_last & !category %in% ""
      }
    }
    out <- dplyr::arrange(
      out,
      !!!sort_by,
      !!missing_last
    )
  }

  groups <- aggregation_groups(out, group_vars)
  columns <- aggregation_percentages(
    out$n,
    out$...any_miss,
    groups$loc,
    contiguous = plain
  )
  if (!drop) {
    columns <- lapply(columns, function(x) replace(x, is.nan(x), NA_real_))
  }
  out[names(columns)] <- columns
  out <- out[c(group_vars, measured, "n", names(columns), "...any_miss")]

  if (total) {
    out <- tab_add_total(out, group_vars, groups, drop)
  }
  order_tab_groups(out, .data, group_vars, group_order, weights)
}

tab_add_total <- function(
  data,
  group_vars = character(0),
  groups,
  drop = TRUE
) {
  if (nrow(data) == 0L) {
    return(data)
  }
  values <- setdiff(names(data), group_vars)
  # Empty strings sort first in Stata, before observed categories.
  measured <- values[seq_len(match("n", values) - 1L)]
  blank <- Reduce(
    `|`,
    lapply(data[measured], function(x) {
      if (is.character(x) || is.factor(x)) x %in% "" else FALSE
    }),
    init = FALSE
  )
  narrow_data <- length(values) <= 11
  if (narrow_data) {
    label <- values[[match("n", values) - 1L]]
    data[[label]] <- tab_display(data[[label]], decode(data[[label]]))
  } else {
    label <- "...tmp"
    data[[label]] <- ""
  }

  group_id <- aggregation_group_id(groups, nrow(data))
  first <- vapply(groups$loc, `[[`, integer(1), 1L)
  group_count <- length(first)
  sum_by <- function(x) {
    as.vector(rowsum(x, factor(group_id, levels = seq_len(group_count))))
  }
  valid_rows <- !data$...any_miss
  total_n <- sum_by(data$n)
  valid_n <- sum_by(data$n * valid_rows)
  miss_n <- total_n - valid_n
  n_valid_rows <- sum_by(as.integer(valid_rows))
  n_miss_rows <- sum_by(as.integer(!valid_rows))

  extra_row <- function(groups, text, n, percent, valid = NULL) {
    row <- vctrs::vec_slice(data[group_vars], first[groups])
    row[[label]] <- rep(text, length(groups))
    row$n <- n[groups]
    row$percent <- percent[groups]
    if (!drop) {
      row$percent[total_n[groups] == 0] <- NA_real_
    }
    if (!is.null(valid)) {
      row$valid <- rep(valid, length(groups))
      if (!drop) {
        row$valid[valid_n[groups] == 0] <- NA_real_
      }
    }
    row
  }
  with_valid <- which(n_valid_rows > 1L & n_miss_rows > 0L)
  with_missing <- which(n_miss_rows > 1L)
  extras <- list(
    extra_row(
      with_valid,
      "Valid Total",
      valid_n,
      valid_n / total_n * 100,
      100
    ),
    extra_row(with_missing, "Missing Total", miss_n, miss_n / total_n * 100),
    extra_row(
      seq_len(group_count),
      "Total",
      total_n,
      rep(100, group_count)
    )
  )
  # Within each group: valid rows, valid total, missing rows, missing total,
  # then the overall total.
  out <- vctrs::vec_rbind(data, !!!extras)
  rank <- c(
    ifelse(valid_rows | blank, 1L, 3L),
    rep(2L, length(with_valid)),
    rep(4L, length(with_missing)),
    rep(5L, group_count)
  )
  owner <- c(group_id, with_valid, with_missing, seq_len(group_count))
  out <- vctrs::vec_slice(out, order(owner, rank, seq_along(owner)))

  if (narrow_data) {
    out
  } else {
    out <- dplyr::rename(out, total = "...tmp")
    dplyr::relocate(
      out,
      tidyselect::all_of(c(
        "total",
        "n",
        "percent",
        "cum",
        "valid",
        "valid_cum"
      )),
      .before = tidyselect::all_of(values[[1L]])
    )
  }
}

append_tab_list <- function(.data, blank_row = FALSE) {
  if (length(.data) == 0L) {
    return(tibble::tibble(
      variable = character(),
      value = character(),
      n = integer(),
      percent = double(),
      cum = double(),
      valid = double(),
      valid_cum = double()
    ))
  }
  ids <- if (is.null(names(.data))) seq_along(.data) else names(.data)
  out <- Map(
    function(table, id) dplyr::mutate(table, variable = id),
    .data,
    ids
  )

  vec_types <- out |>
    vapply(
      function(table) {
        type <- var_type(table$value, abbr = TRUE)
        # Element descriptions refine a family; vctrs checks compatibility below.
        type <- sub("<.*$", "", type)
        if (type %in% c("int", "dbl")) "num" else type
      },
      character(1)
    ) |>
    unique() |>
    length()

  value_types <- lapply(out, function(table) table$value)
  # Combining labelled vectors would relabel later values with earlier labels.
  labels <- lapply(value_types, function(x) {
    if (inherits(x, "haven_labelled")) attr(x, "labels", exact = TRUE)
  })
  compatible_types <- length(unique(labels)) <= 1L &&
    tryCatch(
      {
        do.call(vctrs::vec_ptype_common, unname(value_types))
        TRUE
      },
      vctrs_error_incompatible_type = function(error) FALSE
    )

  if (vec_types > 1 || !compatible_types) {
    out <- lapply(out, function(table) {
      dplyr::mutate(
        table,
        value = tab_display(.data$value, decode(.data$value))
      )
    })
  }

  if (blank_row) {
    out <- lapply(out, function(table) {
      dplyr::add_row(table, variable = NA_character_)
    })
  }

  out <- vctrs::vec_rbind(!!!unname(out)) |>
    dplyr::relocate("variable")

  out
}

tab2_data <- function(
  .data,
  weights = NULL,
  call = rlang::caller_env(),
  drop = TRUE
) {
  .data <- tibble::as_tibble(.data)
  join_name <- paste(names(.data), collapse = " \\ ")
  if (!is.null(dim(.data[[2L]]))) {
    cli::cli_abort(
      "{.var {names(.data)[2L]}} has several columns, so its values can't be column headers.",
      call = call
    )
  }

  if (
    nrow(.data) > 0L &&
      !"n" %in% names(.data) &&
      is.null(getOption("dplyr.legacy_locale")) &&
      all(vapply(
        .data,
        function(x) typeof(x) == "integer" && is.null(attributes(x)),
        logical(1)
      ))
  ) {
    counts <- aggregation_counts(.data, weights)
    rows <- unique(counts[[1L]])
    columns <- sort(unique(counts[[2L]]), na.last = TRUE)
    headers <- number_display(columns, as.character(columns))
    headers[is.na(headers)] <- "NA"
    vctrs::vec_as_names(
      c(join_name, headers),
      repair = "check_unique",
      call = call
    )
    cells <- aggregation_cells(
      counts$n,
      match(counts[[1L]], rows),
      match(counts[[2L]], columns),
      length(rows),
      length(columns)
    )
    return(tibble::new_tibble(stats::setNames(
      c(list(rows), cells),
      c(join_name, headers)
    )))
  }
  .data <- dplyr::rename(.data, {{ join_name }} := 1)
  counts <- tab_counts(.data, weights)
  if (!drop) {
    counts <- tab_expand(counts, names(.data))
  }

  columns <- stata_groups(counts[2L])
  column_values <- columns$key[[1L]]
  order <- vctrs::vec_order(stata_key(column_values))
  headers <- tab_display(column_values, as.character(column_values))
  if (is.double(column_values)) {
    # Decimals such as 0.3 and 0.1 + 0.2 share 15 digits but are distinct.
    alike <- headers %in% headers[duplicated(headers)] & !is.na(column_values)
    headers[alike] <- number_exact(vctrs::vec_data(column_values)[alike])
  }
  blank <- which(!is.na(column_values) & headers == "")
  ordinary <- which(is.na(headers))
  if (length(blank)) {
    headers[blank] <- tab_unused_header("<empty>", c(join_name, headers))
  }
  if (length(ordinary)) {
    used <- c(join_name, headers)
    headers[ordinary] <- if ("NA" %in% used) {
      tab_unused_header("<missing>", used)
    } else {
      "NA"
    }
  }
  # Distinct observed values with identical printed names remain ambiguous.
  headers <- headers[order]
  vctrs::vec_as_names(
    c(join_name, headers),
    repair = "check_unique",
    call = call
  )
  rows <- stata_groups(counts[1L])
  out <- tibble::as_tibble(rows$key)
  if (!nrow(counts)) {
    return(out)
  }
  row_id <- aggregation_group_id(rows, nrow(counts))
  column_id <- match(aggregation_group_id(columns, nrow(counts)), order)
  out[headers] <- aggregation_cells(
    counts$n,
    row_id,
    column_id,
    length(rows$loc),
    length(columns$loc)
  )
  out
}

tab_unused_header <- function(label, used) {
  name <- label
  suffix <- 0L
  while (name %in% used) {
    suffix <- suffix + 1L
    name <- paste0(label, suffix)
  }
  name
}

order_tab_groups <- function(
  out,
  data,
  group_vars,
  group_order,
  weights = NULL,
  groups = NULL
) {
  if (group_order == "keys" || length(group_vars) == 0L || nrow(out) == 0L) {
    return(out)
  }
  if (is.null(groups)) {
    groups <- aggregation_groups(data, group_vars)
  }
  # Distinct tags and NaN keep separate positions, as in key order.
  keys <- vctrs::vec_slice(groups$key, stata_key_order(groups$key))
  # Group size is the (weighted) number of observations in the group.
  group_sizes <- if (is.null(weights)) {
    lengths(groups$loc)
  } else {
    aggregation_group_sums(weights, groups$loc)
  }
  sizes <- group_sizes[vctrs::vec_match(
    stata_keys(keys),
    stata_keys(groups$key)
  )]
  missing_keys <- Reduce(`|`, lapply(keys, stata_missing))
  ranked_keys <- keys[
    order(missing_keys, -sizes, seq_len(nrow(keys))),
    ,
    drop = FALSE
  ]
  group_id <- vctrs::vec_match(
    stata_keys(out[group_vars]),
    stata_keys(ranked_keys)
  )
  out[order(group_id, seq_len(nrow(out))), , drop = FALSE]
}

# Margins, when present, already hold the original count denominators.
tab2_percent <- function(out, pct, total) {
  if (!nrow(out)) {
    return(out)
  }
  cells <- unname(as.matrix(out[-1L]))
  rows <- nrow(cells)
  cols <- ncol(cells)
  base <- switch(
    pct,
    row = if (total) cells[, cols] else rowSums(cells),
    column = if (total) cells[rows, ] else colSums(cells),
    overall = if (total) cells[rows, cols] else sum(cells)
  )
  base[base == 0] <- NA_real_
  for (j in seq_len(cols)) {
    divisor <- if (pct == "column") base[[j]] else base
    out[[j + 1L]] <- cells[, j] / divisor * 100
  }
  out
}

tab2_add_total <- function(out, .data, call = rlang::caller_env()) {
  if (nrow(out) == 0L) {
    return(out)
  }
  if ("total" %in% names(out)[-1L]) {
    cli::cli_abort(
      "Column category {.val total} is reserved for totals in {.code tab2(.total = TRUE)}. Recode this category first, or omit {.arg .total}.",
      call = call
    )
  }

  out <- out |>
    dplyr::mutate(
      dplyr::across(
        -1,
        ~ replace_missing(.x, 0)
      )
    )
  out[[1L]] <- tab_display(out[[1L]], decode(out[[1L]]))

  out_sum <- out[1L, , drop = FALSE]
  out_sum[[1L]] <- "total"
  for (col in names(out)[-1L]) {
    out_sum[[col]] <- sum(out[[col]])
  }

  out <- dplyr::bind_rows(out, out_sum)
  counts <- out[-1L]
  totals <- rowSums(as.matrix(counts))
  # sum(integer) retains integer storage unless any row overflows that range.
  if (
    all(vapply(counts, is.integer, logical(1))) &&
      all(totals <= .Machine$integer.max)
  ) {
    totals <- as.integer(totals)
  }
  out$total <- totals

  out
}

result_to_flextable <- function(
  tb,
  group_vars,
  fre1 = FALSE,
  fre2 = FALSE,
  call = rlang::caller_env()
) {
  if (!requireNamespace("flextable", quietly = TRUE)) {
    cli::cli_abort(
      c(
        "{.code .type = \"flextable\"} requires the optional {.pkg flextable} package.",
        i = "Install it with {.code install.packages(\"flextable\")}."
      ),
      call = call
    )
  }
  if (fre2) {
    tb <- tb |>
      dplyr::mutate(
        dplyr::across(
          1,
          ~ replace_missing(tab_display(.x, decode(.x)), "NA")
        )
      )
  } else if (fre1) {
    tb <- tb |>
      dplyr::mutate(
        dplyr::across(
          dplyr::all_of(
            c(group_vars, "value")
          ),
          ~ ifelse(
            is.na(variable),
            NA,
            replace_missing(tab_display(.x, decode(.x)), "NA")
          )
        )
      )
  } else {
    tb <- tb |>
      dplyr::mutate(
        dplyr::across(
          -dplyr::any_of(
            c("n", "percent", "cum", "valid", "valid_cum")
          ),
          ~ replace_missing(tab_display(.x, decode(.x)), "NA")
        )
      )
  }
  ft <- tb |>
    flextable::as_flextable(
      max_row = 1e3
    )

  ft
}

xtab_fisher <- function(out, test_missing) {
  counts <- as.matrix(out[-1L])
  counts <- counts[rowSums(counts) > 0, colSums(counts) > 0, drop = FALSE]
  if (!identical(dim(counts), c(2L, 2L))) {
    cli::cli_abort(
      c(
        "Fisher's exact test requires two nonempty rows and two nonempty columns.",
        if (test_missing && any(dim(counts) > 2L)) {
          c(
            i = "Use {.code .missing = FALSE} to tabulate and test complete cases."
          )
        }
      )
    )
  }
  if (sum(counts) > .Machine$integer.max) {
    cli::cli_abort(
      "Fisher's exact test requires a total within the integer range."
    )
  }
  test <- stats::fisher.test(counts)
  result <- tibble::tibble(
    p_value = test$p.value,
    odds_ratio = unname(test$estimate),
    conf_low = test$conf.int[1L],
    conf_high = test$conf.int[2L]
  )
  text <- sprintf(
    "Fisher's exact p = %.4g   Odds ratio = %.4g (95%% CI %.4g to %.4g)",
    result$p_value,
    result$odds_ratio,
    result$conf_low,
    result$conf_high
  )
  rlang::inform(text)
  attr(result, "text") <- text
  result
}

# Pearson chi-square test of independence for a cross-tabulation from
# `tab2_data()`, with Cramer's V as in Stata's `tab x y, chi2 V`. Categories
# shown in the table, including missing ones, are tested; rows or columns with
# no observations are dropped. For 2 x 2 tables, V keeps its sign, as in Stata.
xtab_chi2 <- function(out) {
  counts <- as.matrix(out[-1L])
  counts <- counts[rowSums(counts) > 0, colSums(counts) > 0, drop = FALSE]
  n <- sum(counts)
  # Integer cell products in 2 x 2 tables overflow beyond about 46,000 per cell.
  storage.mode(counts) <- "double"
  statistic <- p_value <- cramers_v <- NA_real_
  df <- NA_integer_
  if (nrow(counts) >= 2L && ncol(counts) >= 2L) {
    row_totals <- rowSums(counts)
    column_totals <- colSums(counts)
    expected <- outer(row_totals, column_totals) / n
    statistic <- sum((counts - expected)^2 / expected)
    df <- as.integer((nrow(counts) - 1L) * (ncol(counts) - 1L))
    p_value <- stats::pchisq(statistic, df, lower.tail = FALSE)
    cramers_v <- if (df == 1L) {
      (counts[1L, 1L] * counts[2L, 2L] - counts[1L, 2L] * counts[2L, 1L]) /
        sqrt(prod(row_totals) * prod(column_totals))
    } else {
      sqrt(statistic / (n * (min(dim(counts)) - 1L)))
    }
    cramers_v <- unname(cramers_v)
    text <- c(
      sprintf("Pearson chi2(%d) = %.4f   Pr = %.3f", df, statistic, p_value),
      sprintf("Cramer's V = %.4f", cramers_v)
    )
  } else {
    text <- paste(
      "Pearson chi2 is not computed: the table needs at least two rows and",
      "two columns with observations."
    )
  }
  # Fixed-width statistics output, so keep its spacing as written.
  rlang::inform(paste(text, collapse = "\n"))
  test <- tibble::tibble(
    statistic = statistic,
    df = df,
    p_value = p_value,
    cramers_v = cramers_v,
    n = n
  )
  attr(test, "text") <- text
  test
}
