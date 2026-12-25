# Every exported function and argument name is chosen by the maintainer. This
# test fails when a name is added, renamed or removed without updating the list.
# See "Approval of names" in CONTRIBUTING.md before changing the file.
test_that("exported functions and arguments have approved names", {
  approved <- readLines(test_path("approved-names.txt"), encoding = "UTF-8")
  approved <- approved[nzchar(approved) & !startsWith(approved, "#")]
  exports <- sort(getNamespaceExports("tidystata"), method = "radix")
  current <- vapply(
    exports,
    function(name) {
      arguments <- names(formals(getExportedValue("tidystata", name)))
      trimws(paste0(name, ": ", paste(arguments, collapse = " ")))
    },
    character(1),
    USE.NAMES = FALSE
  )
  expect_identical(setdiff(current, approved), character())
  expect_identical(setdiff(approved, current), character())
})
