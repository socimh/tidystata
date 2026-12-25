# Inspect syntax without evaluating expressions or injected selections.
aggregation_selection <- function(data, by, dots, multi = FALSE) {
  if (identical(class(data), "data.frame") && length(attributes(data)) > 3L) {
    return(NULL)
  }
  if (
    !identical(class(data), "data.frame") &&
      !identical(class(data), c("tbl_df", "tbl", "data.frame"))
  ) {
    return(NULL)
  }
  columns <- names(data)
  if (
    !identical(
      columns,
      vctrs::vec_as_names(columns, repair = "unique", quiet = TRUE)
    )
  ) {
    return(NULL)
  }
  group <- character()
  if (!rlang::quo_is_null(by)) {
    key <- rlang::quo_get_expr(by)
    if (multi && is.call(key) && identical(key[[1L]], quote(c))) {
      keys <- as.list(key)[-1L]
      if (
        !length(keys) ||
          !is.null(names(keys)) ||
          !all(vapply(keys, is.symbol, logical(1)))
      ) {
        return(NULL)
      }
      group <- as.character(keys)
    } else if (is.symbol(key)) {
      group <- as.character(key)
    } else {
      return(NULL)
    }
    if (anyDuplicated(group) || !all(group %in% columns)) {
      return(NULL)
    }
  }
  args <- as.list(dots)[-1L]
  if (!is.null(names(args)) || !all(vapply(args, is.symbol, logical(1)))) {
    return(NULL)
  }
  vars <- if (length(args)) as.character(args) else setdiff(columns, group)
  if (anyDuplicated(vars) || !all(vars %in% columns) || any(vars %in% group)) {
    return(NULL)
  }
  list(group = group, vars = vars)
}

# Prepared row groups retain native keys and integer row locations. No class
# conversion or global cache belongs in the computational boundary.
aggregation_groups <- function(data, group_vars) {
  if (!length(group_vars)) {
    return(list(
      key = NULL,
      loc = list(seq_len(nrow(data)))
    ))
  }
  stata_groups(data[group_vars])
}

aggregation_group_id <- function(groups, size) {
  id <- integer(size)
  id[unlist(groups$loc, use.names = FALSE)] <- rep.int(
    seq_along(groups$loc),
    lengths(groups$loc)
  )
  id
}

# Each cumulative sum starts afresh: a zero-weight group must not poison later
# groups, and a large preceding total must not cancel small increments. The
# native group sums match sum() and cumsum() on each group's slice exactly.
aggregation_percentages <- function(n, missing, locs, contiguous = FALSE) {
  n <- as.double(n)
  single <- length(locs) == 1L
  if (!single) {
    id <- if (contiguous) {
      rep.int(seq_along(locs), lengths(locs))
    } else {
      aggregation_group_id(list(loc = locs), length(n))
    }
  }
  total <- group_sum_dbl(n, locs)
  if (!single) {
    total <- total[id]
  }
  percent <- n / total * 100
  cum <- group_cumsum_dbl(percent, locs)
  if (!any(missing) && isTRUE(all(total > 0))) {
    return(list(percent = percent, cum = cum, valid = percent, valid_cum = cum))
  }
  valid_total <- group_sum_dbl(replace(n, missing, 0), locs)
  if (!single) {
    valid_total <- valid_total[id]
  }
  valid <- n / valid_total * 100
  # As ifelse() did, an undetermined test also gives NA.
  absent <- missing | valid_total == 0
  valid[is.na(absent) | absent] <- NA_real_
  # Empty strings sort before observed strings. Skip their mass without
  # poisoning the rest of the valid cumulative distribution.
  running <- group_cumsum_dbl(replace(valid, missing, 0), locs)
  running[missing] <- NA_real_
  list(
    percent = percent,
    cum = cum,
    valid = valid,
    valid_cum = running
  )
}

aggregation_counts <- function(data, weights) {
  if (ncol(data) == 1L) {
    x <- data[[1L]]
    if (
      (!is.object(x) && typeof(x) %in% c("integer", "logical")) ||
        identical(class(x), "factor") ||
        identical(class(x), c("ordered", "factor"))
    ) {
      range <- tab_integer_range(x)
      if (!is.null(range)) {
        counts <- tab_count_dense(
          x,
          range,
          NULL,
          integer(),
          integer(),
          weights,
          TRUE
        )
        out <- as.list(vctrs::vec_slice(data, counts[[1L]]))
        out$n <- counts[[2L]]
        return(out)
      }
    }
  }
  compact <- ncol(data) == 2L &&
    (nrow(data) >= 100000L || all(vapply(data, is.integer, logical(1)))) &&
    all(vapply(
      data,
      function(x) {
        (!is.object(x) &&
          typeof(x) %in% c("logical", "integer", "character")) ||
          identical(class(x), "factor") ||
          identical(class(x), c("ordered", "factor"))
      },
      logical(1)
    ))
  if (compact) {
    integer_column <- which(vapply(
      data,
      function(x) typeof(x) %in% c("integer", "logical"),
      logical(1)
    ))[1L]
    if (!is.na(integer_column)) {
      range <- tab_integer_range(data[[integer_column]])
      other <- data[[3L - integer_column]]
      if (!is.null(range)) {
        order <- integer()
        if (is.character(other)) {
          dictionary <- tab_character_id(other, nrow(data) %/% sum(range[2:3]))
          other_range <- integer()
          if (!is.null(dictionary)) {
            keys <- vctrs::vec_locate_sorted_groups(
              vctrs::vec_slice(other, dictionary[[2L]]),
              nan_distinct = TRUE
            )
            order <- integer(length(dictionary[[2L]]))
            order[vapply(keys$loc, `[[`, integer(1), 1L)] <- seq_along(order) -
              1L
            other <- dictionary[[1L]]
          }
        } else {
          other_range <- tab_integer_range(other)
          dictionary <- other_range
        }
        if (!is.null(dictionary)) {
          counts <- tab_count_dense(
            data[[integer_column]],
            range,
            other,
            other_range,
            order,
            weights,
            integer_column == 1L
          )
          if (!is.null(counts)) {
            out <- as.list(vctrs::vec_slice(data, counts[[1L]]))
            out$n <- counts[[2L]]
            return(out)
          }
        }
      }
    }
  }
  groups <- stata_groups(data, sorted = TRUE)
  out <- as.list(groups$key)
  out$n <- if (is.null(weights)) {
    lengths(groups$loc)
  } else {
    aggregation_group_sums(weights, groups$loc)
  }
  out
}

# Like vapply(locs, function(loc) sum(weights[loc]), numeric(1)).
aggregation_group_sums <- function(weights, locs) {
  group_sum_dbl(as.double(weights), locs)
}

aggregation_cells <- function(n, row, column, nrow, ncol) {
  cells <- matrix(if (is.integer(n)) 0L else 0, nrow, ncol)
  cells[cbind(row, column)] <- n
  lapply(seq_len(ncol), function(j) cells[, j])
}

# Stata treats an empty string as missing, including in indicator inputs.
stata_missing <- function(x) {
  if (is.character(x) || is.factor(x)) {
    return(detect_missing(x) | as.character(x) %in% "")
  }
  detect_missing(x)
}

# vctrs equates all NA payloads. Use an additional sort key for tagged
# missings only, then take representatives from the original vectors.
stata_key <- function(x) {
  if (!is.double(x) || !is.null(dim(x)) || !anyNA(x)) {
    return(x)
  }
  tag <- haven::na_tag(x)
  if (all(is.na(tag))) {
    return(x)
  }
  tag[is.na(tag)] <- ""
  vctrs::new_data_frame(list(value = x, tag = tag))
}

stata_keys <- function(data) {
  keys <- lapply(data, stata_key)
  if (!any(vapply(keys, is.data.frame, logical(1)))) {
    return(data)
  }
  vctrs::new_data_frame(keys, n = nrow(data))
}

# Sorted positions of distinct keys, in the order of stata_groups(sorted = TRUE).
stata_key_order <- function(keys) {
  groups <- vctrs::vec_locate_sorted_groups(
    stata_keys(keys),
    nan_distinct = TRUE
  )
  as.integer(unlist(groups$loc, use.names = FALSE))
}

stata_groups <- function(data, sorted = FALSE) {
  keys <- stata_keys(data)
  groups <- if (sorted) {
    vctrs::vec_locate_sorted_groups(keys, nan_distinct = TRUE)
  } else {
    vctrs::vec_group_loc(keys)
  }
  if (any(vapply(keys, is.data.frame, logical(1)))) {
    first <- vapply(groups$loc, `[[`, integer(1), 1L)
    groups$key <- vctrs::vec_slice(data, first)
  }
  as.list(groups)
}
