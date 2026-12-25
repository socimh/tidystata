#' @description
#' Inspect variables, calculate summary statistics, and tabulate categories
#' with short R commands. Reuse the resulting tables for filtering, joining,
#' and plotting. The package also supports column selection, row
#' calculations, and binning.
#' Use [tab()], [summ()], and [codebook()] to start exploring a dataset.
#'
#' @section Tutorials:
#' Read `vignette("getting-started", package = "tidystata")` for a short workflow
#' and `vignette("containers-and-missing-values", package = "tidystata")` for
#' output containers, grouping and missing-value conventions.
#'
#' @section Compatibility:
#' Selected operations follow Stata conventions. Use [findit()] to look up
#' the R equivalent of a Stata command, such as `findit(reg)` or
#' `findit("merge 1:1 id")`.
#'
#' @keywords internal
"_PACKAGE"

## usethis namespace: start
#' @importFrom rlang := .data
#' @importFrom stats IQR mad median quantile sd
#' @useDynLib tidystata, .registration = TRUE
## usethis namespace: end
NULL
