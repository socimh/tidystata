# Changelog

## tidystata 0.5.0

### Breaking changes

- Result columns have the same name in every function. Variable names
  are in `variable` in
  [`summ()`](https://socimh.github.io/tidystata/reference/summ.md),
  [`tabstat()`](https://socimh.github.io/tidystata/reference/summ.md),
  [`variables()`](https://socimh.github.io/tidystata/reference/variables.md),
  [`variables_search()`](https://socimh.github.io/tidystata/reference/variables.md)
  and `ds(.type = "table")`, which used `name`. The observed count in
  [`misstable()`](https://socimh.github.io/tidystata/reference/misstable.md)
  is `n` instead of `valid_n`. The chi-squared test attached to
  [`tab2()`](https://socimh.github.io/tidystata/reference/tab.md) and
  [`fre2()`](https://socimh.github.io/tidystata/reference/tab.md)
  reports `p` instead of `p_value`.
- `valid_pct` in
  [`summ()`](https://socimh.github.io/tidystata/reference/summ.md) and
  [`tabstat()`](https://socimh.github.io/tidystata/reference/summ.md) is
  a percentage from 0 to 100, like every other percentage. It was a
  fraction from 0 to 1.
- [`summ()`](https://socimh.github.io/tidystata/reference/summ.md)
  tables for dates and times list the statistics in the same order as
  for numbers, by default (`min`, `mean`, `sd`, `max`) and with
  `.detail = TRUE`.
- [`misstable()`](https://socimh.github.io/tidystata/reference/misstable.md),
  [`corr()`](https://socimh.github.io/tidystata/reference/corr.md),
  [`pwcorr()`](https://socimh.github.io/tidystata/reference/corr.md),
  [`spearman()`](https://socimh.github.io/tidystata/reference/corr.md)
  and
  [`duplicates_report()`](https://socimh.github.io/tidystata/reference/keys.md)
  return the table class of the input (data frame, tibble or
  data.table), as the other functions do. They always returned tibbles
  before.
- Frequency weights must be integers. Zero weights exclude rows from
  counts, estimates and quantile codes. A `.by` group whose weights are
  all zero is omitted.
- Numeric summaries return zero for an empty sum and raw median absolute
  deviation. Multiply raw MAD by 1.4826 for the former scale.
- [`cut_breaks()`](https://socimh.github.io/tidystata/reference/cut.md)
  returns ordered intervals by default. With explicit left-closed
  boundaries, values outside the range and at the upper endpoint become
  missing. Use `labels = NULL` for lower endpoints or `labels = FALSE`
  for zero-based codes. Explicit left-closed boundaries must be strictly
  increasing. Quantile bins now accept constants and check group limits.
- [`codebook()`](https://socimh.github.io/tidystata/reference/codebook.md)
  includes missing counts and percentages (`miss_n` and `miss_pct`)
  before `unique`.
- Empty strings count as missing in tables, indicators, codebooks and
  row counts. Stata missing tags remain distinct in groups, tabulations,
  duplicate checks, merge keys, panel IDs and row categories.
- Weighted Pearson correlations use Stata’s centering.
- [`destring()`](https://socimh.github.io/tidystata/reference/type_conversion.md)
  reads factor levels as it reads text. Levels such as `""` become
  missing and overflowing levels become `NA` with a warning, instead of
  returning the factor’s integer codes.

### New features

- [`row_mean()`](https://socimh.github.io/tidystata/reference/row_egen.md)
  accepts `.min_n` to require a minimum number of observed items. For
  example, `row_mean(items, .min_n = 3)` returns a missing score for
  rows with fewer than three answers. The default remains one answer.
- [`findit()`](https://socimh.github.io/tidystata/reference/findit.md)
  adds survey table recipes for cell, row and column proportions. The
  survey-analysis vignette compares survey and srvyr estimates with
  Stata.
- `codebook(.detail = TRUE)` adds statistics that suit each variable’s
  type: numeric summaries, the most frequent category, text lengths,
  logical shares and calendar ranges.
- Use `.missing = FALSE` to omit missing responses from frequency tables
  and their tests, or to exclude missing group keys in
  [`tabstat()`](https://socimh.github.io/tidystata/reference/summ.md).
  Two-way tests report when they include missing categories.
- [`mrtab()`](https://socimh.github.io/tidystata/reference/mrtab.md)
  reports multiple selections by respondent and by response. By default
  a respondent must select at least one item. Set `.include = TRUE` to
  count respondents who answered at least one item, including
  nonselections.
- [`tab2()`](https://socimh.github.io/tidystata/reference/tab.md) and
  [`fre2()`](https://socimh.github.io/tidystata/reference/tab.md) offer
  two-sided Fisher exact tests for 2×2 tables with `.exact = TRUE`,
  named after the `exact` option of Stata’s `tabulate`.
- [`tab()`](https://socimh.github.io/tidystata/reference/tab.md) and
  related functions keep unused levels and labelled categories with
  `.drop = FALSE`.
- [`tab2()`](https://socimh.github.io/tidystata/reference/tab.md) and
  [`fre2()`](https://socimh.github.io/tidystata/reference/tab.md) accept
  `.pct = "row"`, `"column"` or `"cell"`, after the options of Stata’s
  `tabulate`. Counts remain the default.
- [`stata_lag()`](https://socimh.github.io/tidystata/reference/panel.md),
  [`stata_lead()`](https://socimh.github.io/tidystata/reference/panel.md)
  and
  [`stata_diff()`](https://socimh.github.io/tidystata/reference/panel.md)
  accept an optional `id` vector for processing several panels in one
  call.

### Comparability with Stata

- A comparison against StataNow 19.5 covers summary statistics,
  correlations, tables, recoding, merges and panel operations. The
  randomized runs checked 6,774,630 values across 150 datasets,
  including individual rows and missing positions. Continuous results
  agreed within 1e-12 times the larger of 1 and the absolute Stata
  value. All 1,094 p-value comparisons agreed on whether the p-value was
  below 0.05.
- Pearson tests on three nearly collinear observations now follow
  Stata’s covariance rounding. Spearman tests round intermediate rank
  sums as Stata does, improving agreement for larger samples and sparse
  ties. Warnings flag constant ranks, undefined beta tails and tests
  with two observations.

### Correctness fixes

- Grouped cross-tabs give each table a distinct name, including when a
  key contains both the text `"NA"` and missing values. Frequency
  ordering places groups with empty-string keys after groups with
  complete keys.
- Declared frequency levels preserve observed tagged missing categories
  and counts. Empty strings sort consistently across grouping types.
  Cross-tabs distinguish literal `"NA"` from missing column categories,
  and stacked tables preserve displayed missing tags. Tagged missing
  values with value labels display their labels; unlabelled tags display
  as `.a`. Ties in frequency group order follow key order for distinct
  tags and `NaN`.
- Pearson correlations apply Stata’s three-observation rounding in both
  wide and long output.
- Empty cutpoint vectors give a clear error, duplicate panel times get a
  hint specific to the call, and numeric overflow in
  [`destring()`](https://socimh.github.io/tidystata/reference/type_conversion.md)
  is reported as an invalid conversion. Warnings shorten long inputs,
  and
  [`readr::problems()`](https://readr.tidyverse.org/reference/problems.html)
  retains the full text.
- Spearman warnings caught by
  [`tryCatch()`](https://rdrr.io/r/base/conditions.html) or
  `options(warn = 2)` no longer leave native memory allocated.
- [`stata_lag()`](https://socimh.github.io/tidystata/reference/panel.md),
  [`stata_lead()`](https://socimh.github.io/tidystata/reference/panel.md)
  and
  [`stata_diff()`](https://socimh.github.io/tidystata/reference/panel.md)
  return missing values for infinite times. They previously matched such
  a row with itself.
- [`fre()`](https://socimh.github.io/tidystata/reference/tab.md),
  [`tab2()`](https://socimh.github.io/tidystata/reference/tab.md),
  [`as_dummy()`](https://socimh.github.io/tidystata/reference/as_dummy.md)
  and mixed `summ(.type = "table")` results write values such as 100000
  in full instead of as `1e+05`.
  [`tab2()`](https://socimh.github.io/tidystata/reference/tab.md) gives
  separate columns to decimals that print alike, such as `0.3` and
  `0.1 + 0.2`, instead of stopping.
- [`stata_merge()`](https://socimh.github.io/tidystata/reference/stata_merge.md)
  reports only the rows it keeps, as Stata does. If an `assert` check
  fails, the report still counts every group.
- The [`tab()`](https://socimh.github.io/tidystata/reference/tab.md) and
  [`fre()`](https://socimh.github.io/tidystata/reference/tab.md)
  families explain an empty result when only grouping columns are
  selected, as in `tab(d, g, .by = g)`.
- `cut_length(labels = TRUE)` returns interval labels, as in the other
  cut helpers.
  [`mrtab()`](https://socimh.github.io/tidystata/reference/mrtab.md)
  gives a clear error when a grouping column has a result column’s name,
  and
  [`row_mean()`](https://socimh.github.io/tidystata/reference/row_egen.md)
  rejects a `.min_n` above the number of selected columns.

### Performance

- Large grouped summaries, Pearson correlations, missingness tables and
  quantile bins use faster calculations. Optional OpenMP support speeds
  up large grouped summaries, listwise Pearson correlations and wide
  integer codebooks. The default remains one thread. Set
  `options(tidystata.threads = 2L)` through `6L` to request additional
  threads.
- [`codebook()`](https://socimh.github.io/tidystata/reference/codebook.md)
  processes wide integer datasets in batches. Panel shifts use direct
  lookup for compact, interleaved panels.
  [`destring()`](https://socimh.github.io/tidystata/reference/type_conversion.md),
  [`tostring()`](https://socimh.github.io/tidystata/reference/type_conversion.md)
  and
  [`encode()`](https://socimh.github.io/tidystata/reference/type_conversion.md)
  avoid repeated work on large inputs.
- [`spearman()`](https://socimh.github.io/tidystata/reference/corr.md)
  reduces selection and result construction overhead for ungrouped
  numeric data, especially for a single pair of variables.
- Grouped means reuse compact keys and avoid unnecessary row buffers.
  Numeric summaries can skip a full missingness scan when an early
  observation is present, even if the first value is missing.
- [`tab()`](https://socimh.github.io/tidystata/reference/tab.md) and
  [`tab1()`](https://socimh.github.io/tidystata/reference/tab.md) reduce
  overhead for small integer tables.
  [`misstable()`](https://socimh.github.io/tidystata/reference/misstable.md)
  scans numeric columns directly for grouped counts, and
  [`duplicates_report()`](https://socimh.github.io/tidystata/reference/keys.md)
  counts unsorted integer key pairs directly when their ranges are
  compact.
- [`misstable()`](https://socimh.github.io/tidystata/reference/misstable.md)
  and
  [`duplicates_report()`](https://socimh.github.io/tidystata/reference/keys.md)
  resolve bare column names without evaluating a selection, which
  removes most of their fixed cost on small data.
  [`summ()`](https://socimh.github.io/tidystata/reference/summ.md) and
  [`tabstat()`](https://socimh.github.io/tidystata/reference/summ.md)
  also skip checks that plain numeric columns and default options do not
  need, so small summaries without groups or by one text column take
  about a quarter of the time or less. Tables of integer and factor
  columns count faster when missing values are scattered through the
  data, and
  [`tab()`](https://socimh.github.io/tidystata/reference/tab.md) and
  [`tab1()`](https://socimh.github.io/tidystata/reference/tab.md) use
  their direct route for plain integer columns of any length.

### Documentation

- The [`xtile()`](https://socimh.github.io/tidystata/reference/cut.md)
  help explains how missing measurements and weights count toward
  Stata’s quantile group limit.
- The frequency table help explains where empty-string rows appear and
  how they contribute to missing subtotals.

### Tests

- Tests no longer rely on `dB` being a nonlinear unit, which changes in
  the next version of units ([@Enchufa2](https://github.com/Enchufa2),
  [\#16](https://github.com/socimh/tidystata/issues/16)).

## tidystata 0.4.3

CRAN release: 2026-12-10

- Spearman p-values
  ([`spearman()`](https://socimh.github.io/tidystata/reference/corr.md),
  `pwcorr(.method = "spearman")`) no longer differ in the eighth
  significant digit on platforms where GCC fuses multiply-adds by
  default, such as Linux on ARM64.
- Tests that require results identical to base R are skipped when R is
  built without long double. Unexpected test warnings fail development
  and CI runs, but no longer fail CRAN’s checks.

## tidystata 0.4.2

CRAN release: 2026-12-08

- Clarified the package title and description for CRAN resubmission.
- [`findit()`](https://socimh.github.io/tidystata/reference/findit.md)
  help uses `\donttest{}` with an interactive guard for editor and
  clipboard examples.
- Exhaustive coverage, stress and catalogue test suites are skipped on
  CRAN to shorten check time; they still run in development and CI.

## tidystata 0.4.1

- Shorter, task-focused help, with editor and clipboard lookup guidance
  under
  [`findit()`](https://socimh.github.io/tidystata/reference/findit.md).
- Clearer README examples and frequency-table headings.
- Removed the unused `lifecycle` dependency.

## tidystata 0.4.0

- Added
  [`corr()`](https://socimh.github.io/tidystata/reference/corr.md),
  [`spearman()`](https://socimh.github.io/tidystata/reference/corr.md),
  [`encode()`](https://socimh.github.io/tidystata/reference/type_conversion.md)
  and Stata-style
  [`stata_recode()`](https://socimh.github.io/tidystata/reference/stata_recode.md)
  ([`recode()`](https://socimh.github.io/tidystata/reference/stata_recode.md)).
  [`pwcorr()`](https://socimh.github.io/tidystata/reference/corr.md)
  gains listwise deletion and p-value adjustments; Spearman p-values now
  use Stata 18’s beta approximation.
- [`findit()`](https://socimh.github.io/tidystata/reference/findit.md)
  accepts Stata text, improves matching and statistical examples, and
  adds editor/clipboard helpers. The bilingual reference uses smaller
  chapters.
- Breaking changes:
  [`as_character()`](https://socimh.github.io/tidystata/reference/type_conversion.md)
  now aliases
  [`tostring()`](https://socimh.github.io/tidystata/reference/type_conversion.md);
  use
  [`decode()`](https://socimh.github.io/tidystata/reference/type_conversion.md)
  for labels. `pct()` is removed; use
  [`pc()`](https://socimh.github.io/tidystata/reference/std.md). Preview
  helpers become
  [`preview()`](https://socimh.github.io/tidystata/reference/preview.md)
  and
  [`unpreview()`](https://socimh.github.io/tidystata/reference/preview.md),
  with head/tail and interval shortcuts; former names and row-slicing
  helpers are removed without aliases.
- [`isid()`](https://socimh.github.io/tidystata/reference/keys.md)
  replaces `.missok` with `.missing` and rejects empty strings by
  default.
  [`capture()`](https://socimh.github.io/tidystata/reference/capture.md)
  returns the result or invisible `NULL`, replacing Booleans.
- Added label-based dummy names and `.type = "tibble"` for
  [`ds()`](https://socimh.github.io/tidystata/reference/names.md),
  [`summ()`](https://socimh.github.io/tidystata/reference/summ.md) and
  [`tabstat()`](https://socimh.github.io/tidystata/reference/summ.md).
  Summary annotations now use messages.
- Faster, leaner calculations; fixes for weights, missing values,
  conversions, binning, dummy variables and input validation. Clearer
  help and previews.

## tidystata 0.3.2

- Fixed weighted summaries, percentile overflow and
  grouping/weight-column selection in summaries, tabulations and
  correlations.
- [`stata_merge()`](https://socimh.github.io/tidystata/reference/stata_merge.md)
  preserves master keys and matched values, retaining shared values on
  using-only rows.
- Binning handles SPSS missing values and rejects `integer64`; row
  extrema handle one-row groups and missing constants correctly.
- [`tostring()`](https://socimh.github.io/tidystata/reference/type_conversion.md)
  avoids scientific notation;
  [`destring()`](https://socimh.github.io/tidystata/reference/type_conversion.md)
  handles labelled text and rejects doubled signs.
  [`misstable()`](https://socimh.github.io/tidystata/reference/misstable.md)
  counts SPSS missing values.
- Fixed assertion collisions, factor ordering, Cramer’s V, empty dummy
  inputs, selection validation and other edge cases.

## tidystata 0.3.1

- Added a searchable bilingual Stata-to-R reference with source-linked
  examples, alternative approaches and command/package indexes.
- [`findit()`](https://socimh.github.io/tidystata/reference/findit.md)
  improves statistical mappings, missing-value handling, abbreviations
  and query matching. Variable names and hints customize examples;
  compact defaults retain expandable alternatives, qualifications and
  sources.

## tidystata 0.3.0

- Renamed statart to tidystata, focusing on exploration and preparation;
  removed legacy import/export, regression and plotting wrappers.
- Added
  [`findit()`](https://socimh.github.io/tidystata/reference/findit.md)
  for Stata commands, R functions and plain-language questions, with
  bilingual guides and compact, coloured examples.
- Expanded tabulations, weighted summaries, correlations, missing-value
  reports and grouped calculations.
- Added key checks, duplicate handling, Stata-style merges, panel
  operators, transformations and persistent previews.
- Checked statistical conventions against Stata; preserved table
  containers and consistent missing-value and label handling.
- Faster row calculations and aggregation, with fewer dependencies.
  Requires R 4.1.0 and dplyr 1.1.4 or later; flextable is optional.

## tidystata 0.2.0

- Initial CRAN submission.
