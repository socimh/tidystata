# TEMPORARY DIAGNOSTIC (not for CRAN): copied over tests/testthat.R inside the
# macOS diagnostic workflow only. Keeps CRAN mode (NOT_CRAN unset) and lists
# the test warnings that the CRAN-mode check reporter does not print.
library(testthat)
library(tidystata)

res <- test_check("tidystata", stop_on_failure = FALSE, stop_on_warning = FALSE)
found <- character()
for (t in res) {
  for (r in t$results) {
    if (inherits(r, "expectation_warning")) {
      call <- conditionCall(r)
      found <- c(found, paste0(
        "WARN ", t$file, " | ", t$test, " | ",
        paste(conditionMessage(r), collapse = " "), " | call: ",
        if (is.null(call)) "NULL" else paste(deparse(call), collapse = " ")
      ))
    }
  }
}
cat("\n==== DIAGNOSTIC: ", length(found), " test warning(s) ====\n", sep = "")
cat(found, sep = "\n")
cat("\nlocale: ", Sys.getlocale(), "\n", sep = "")
cat("TZ: '", Sys.getenv("TZ"), "'\n", sep = "")
cat("R: ", R.version.string, " | ", R.version$platform, "\n", sep = "")
