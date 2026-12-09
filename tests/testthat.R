# This file is part of the standard setup for testthat.
# It is recommended that you do not modify it.
#
# Where should you do additional test configuration?
# Learn more about the roles of various files in:
# * https://r-pkgs.org/testing-design.html#sec-tests-files-overview
# * https://testthat.r-lib.org/articles/special-files.html

library(testthat)
library(tidystata)

# Unexpected warnings fail development and CI runs (NOT_CRAN=true). On CRAN,
# where the check reporter does not show them, they do not fail the check.
test_check(
  "tidystata",
  stop_on_warning = identical(Sys.getenv("NOT_CRAN"), "true")
)
