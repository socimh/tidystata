# Native kernels accumulate in C long double, as base R does internally. On a
# build of R without long double (CRAN's noLD check, where
# `.Machine$sizeof.longdouble` is 0), base R accumulates in double, so exact
# agreement with base R is undefined for cancellation- or overflow-prone data.
skip_if_r_without_long_double <- function() {
  skip_if_not(
    isTRUE(.Machine$sizeof.longdouble > 0),
    "R was built without long double"
  )
}
