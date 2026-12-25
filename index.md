# tidystata

[tidystata](https://socimh.github.io/tidystata/) provides short R
commands for inspecting variables, summarizing measurements, tabulating
categories, and preparing new columns. Select variables with tidyselect
helpers and calculate by group with `.by`. Use the resulting tables for
filtering, joining, and plotting.

[中文介绍](https://github.com/socimh/tidystata/blob/master/README.zh.md)

## Installation

The examples below need tidystata **0.5.0** or later. Check your version
with `packageVersion("tidystata")`. Earlier versions can interpret new
arguments such as `.missing` and `.min_n` as data columns, which can
change the results without a warning.

**Release on [CRAN](https://CRAN.R-project.org/package=tidystata)**

``` r

install.packages("tidystata")
```

**Development version on GitHub**

``` r

# install.packages("pak")
pak::pak("socimh/tidystata")
```

Development builds can share a version number. Before using `.min_n` to
score a scale, check that your installed build supports it.

``` r

stopifnot(".min_n" %in% names(formals(tidystata::row_mean)))
```

## Core functions

``` r

library(tidystata)
library(dplyr)
```

### codebook(): describe every variable

``` r

codebook(lifeexp)
#> # A tibble: 6 x 7
#>   variable  label                    type             n miss_n miss_pct unique
#>   <chr>     <chr>                    <chr>        <int>  <int>    <dbl>  <int>
#> 1 region    Region                   double+label    68      0     0         3
#> 2 country   Country                  character       68      0     0        68
#> 3 popgrowth Avg. annual % growth     double          68      0     0        32
#> 4 lexp      Life expectancy at birth double          68      0     0        20
#> 5 gnppc     GNP per capita           double          67      1     1.47     64
#> 6 safewater Safe water               double          54     14    20.6      32
```

[`codebook()`](https://socimh.github.io/tidystata/reference/codebook.md)
includes missing counts and percentages. Use
`codebook(lifeexp, .detail = TRUE)` to add statistics that suit each
column’s type.

### summ(): summary statistics

`lexp:safewater` selects the three consecutive variables from `lexp`
through `safewater`, including both endpoints. Other tidyselect helpers
such as
[`ends_with()`](https://tidyselect.r-lib.org/reference/starts_with.html)
and
[`matches()`](https://tidyselect.r-lib.org/reference/starts_with.html)
also work.

``` r

summ(lifeexp, lexp:safewater, .by = region)
#> # A tibble: 9 x 9
#>   region               variable  type      n unique   min    mean       sd   max
#>   <dbl+lbl>            <chr>     <chr> <int>  <int> <dbl>   <dbl>    <dbl> <dbl>
#> 1 1 [Europe & C. Asia] lexp      dbl      44     17    62    72.5     4.95    79
#> 2 1 [Europe & C. Asia] gnppc     dbl      43     42   170 11284.  12920.   46650
#> 3 1 [Europe & C. Asia] safewater dbl      42     25    36    81.6    18.6    100
#> 4 2 [North America]    lexp      dbl      14     13    57    69.7     6.14    79
#> 5 2 [North America]    gnppc     dbl      14     14   410  6294.   9080.   32040
#> 6 2 [North America]    safewater dbl       6      5    40    58      24.0     99
#> 7 3 [South America]    lexp      dbl      10      8    61    70.7     4.06    76
#> 8 3 [South America]    gnppc     dbl      10      9   960  3881    2432.    7960
#> 9 3 [South America]    safewater dbl       6      6    45    65.3    17.0     91
```

### tab(), tab1() and tab2(): frequency tables

Use region and a second category derived from `lifeexp`: whether life
expectancy is at least 70 years. `region:lexp_70` selects these two
columns.

[`tab()`](https://socimh.github.io/tidystata/reference/tab.md) counts
each observed combination, with percentages.

``` r

lifeexp_tab <- lifeexp |>
  transmute(region, lexp_70 = lexp >= 70)

tab(lifeexp_tab, region:lexp_70)
#> # A tibble: 6 x 7
#>   region               lexp_70     n percent   cum valid valid_cum
#>   <dbl+lbl>            <lgl>   <int>   <dbl> <dbl> <dbl>     <dbl>
#> 1 1 [Europe & C. Asia] FALSE      12   17.6   17.6 17.6       17.6
#> 2 1 [Europe & C. Asia] TRUE       32   47.1   64.7 47.1       64.7
#> 3 2 [North America]    FALSE       6    8.82  73.5  8.82      73.5
#> 4 2 [North America]    TRUE        8   11.8   85.3 11.8       85.3
#> 5 3 [South America]    FALSE       3    4.41  89.7  4.41      89.7
#> 6 3 [South America]    TRUE        7   10.3  100   10.3      100
```

[`tab1()`](https://socimh.github.io/tidystata/reference/tab.md) returns
a named list with a separate frequency table for each variable.

``` r

tab1(lifeexp_tab, region:lexp_70)
#> $region
#> # A tibble: 3 x 6
#>   value                    n percent   cum valid valid_cum
#>   <dbl+lbl>            <int>   <dbl> <dbl> <dbl>     <dbl>
#> 1 1 [Europe & C. Asia]    44    64.7  64.7  64.7      64.7
#> 2 2 [North America]       14    20.6  85.3  20.6      85.3
#> 3 3 [South America]       10    14.7 100    14.7     100  
#> 
#> $lexp_70
#> # A tibble: 2 x 6
#>   value     n percent   cum valid valid_cum
#>   <lgl> <int>   <dbl> <dbl> <dbl>     <dbl>
#> 1 FALSE    21    30.9  30.9  30.9      30.9
#> 2 TRUE     47    69.1 100    69.1     100
```

[`tab2()`](https://socimh.github.io/tidystata/reference/tab.md) displays
the joint counts as a cross-table, with region in rows and life
expectancy category in columns.

``` r

tab2(lifeexp_tab, region:lexp_70)
#> # A tibble: 3 x 3
#>   `region \\ lexp_70`  `FALSE` `TRUE`
#>   <dbl+lbl>              <int>  <int>
#> 1 1 [Europe & C. Asia]      12     32
#> 2 2 [North America]          6      8
#> 3 3 [South America]          3      7
```

You can also tabulate continuous variables. When there are many distinct
values, use
[`print_headtail()`](https://socimh.github.io/tidystata/reference/special-print.md)
to see the beginning and end or
[`print_interval()`](https://socimh.github.io/tidystata/reference/special-print.md)
to inspect evenly spaced rows. These helpers shorten the display while
retaining the complete table.

``` r

tab(lifeexp, lexp) |> print_headtail()
#> # A tibble: 20 x 6
#>     lexp     n percent    cum valid valid_cum
#>    <dbl> <int>   <dbl>  <dbl> <dbl>     <dbl>
#>  1    57     1    1.47   1.47  1.47      1.47
#>  2    61     1    1.47   2.94  1.47      2.94
#>  3    62     2    2.94   5.88  2.94      5.88
#>  4    63     1    1.47   7.35  1.47      7.35
#>  5    64     3    4.41  11.8   4.41     11.8 
#>  .     .     .     .      .     .         .  
#> 16    75     4    5.88  72.1   5.88     72.1 
#> 17    76     4    5.88  77.9   5.88     77.9 
#> 18    77     5    7.35  85.3   7.35     85.3 
#> 19    78     4    5.88  91.2   5.88     91.2 
#> 20    79     6    8.82 100     8.82    100   
#> # ... 10 rows omitted in the middle; use print(x, n = Inf) to show all rows.

tab(lifeexp, lexp) |> print_interval()
#> # A tibble: 20 x 6
#>     lexp     n percent    cum valid valid_cum
#>    <dbl> <int>   <dbl>  <dbl> <dbl>     <dbl>
#>  1    57     1    1.47   1.47  1.47      1.47
#>  3    62     2    2.94   5.88  2.94      5.88
#>  5    64     3    4.41  11.8   4.41     11.8 
#>  7    66     1    1.47  14.7   1.47     14.7 
#>  9    68     3    4.41  25     4.41     25   
#> 12    71     6    8.82  47.1   8.82     47.1 
#> 14    73     4    5.88  61.8   5.88     61.8 
#> 16    75     4    5.88  72.1   5.88     72.1 
#> 18    77     5    7.35  85.3   7.35     85.3 
#> 20    79     6    8.82 100     8.82    100   
#> # ... 10 rows omitted between displayed positions; use print(x, n = Inf) to
#> # show all rows.
```

For row percentages use
`fre2(lifeexp_tab, region, lexp_70, .pct = "row")`. Use `.drop = FALSE`
to retain unused categories, or `.exact = TRUE` for an exact test on a
two-by-two table. For select-all questions, `mrtab(d, q1:q5)` reports
percentages of respondents and of selections. Its default denominator
counts people who selected at least one option. Use `.include = TRUE` to
count people who answered but selected none.

[`tab()`](https://socimh.github.io/tidystata/reference/tab.md) and
[`tab2()`](https://socimh.github.io/tidystata/reference/tab.md) include
missing responses by default. Set `.missing = FALSE` for a complete-case
table. Frequency weights must be integers. Zero weights exclude
observations.

## Compatibility

From version 0.5.0, code that uses tidystata should keep working after
an update. Function names, arguments, default values and result columns
stay as they are. If one has to be replaced, the old form keeps working
with a warning for at least one release. Corrections to wrong results
are listed in the [news](https://socimh.github.io/tidystata/news/).

Selected operations follow Stata conventions. The default frequency
tables retain missing responses, as in `tabulate, missing`. The
[`summ()`](https://socimh.github.io/tidystata/reference/summ.md)
function reports raw median absolute deviation as in `egen mad()`. Use
[`varlist()`](https://socimh.github.io/tidystata/reference/varlist.md)
to select columns with Stata-style variable lists.

[`findit()`](https://socimh.github.io/tidystata/reference/findit.md)
recommends matching R functions for Stata commands.

``` r

findit(reg, robust)
```

``` R
# Heteroskedasticity-robust standard errors [fixest]
Stata: regress y x1 x2, robust
R:     fixest::feols(y ~ x1 + x2, data = data, vcov = "hetero")
# Note: Match fixest covariance small-sample corrections and singleton handling with Stata; the same formula does not guarantee identical standard errors or retained observations.

# 17 broader regress examples. Browse the family: findit(regress)
```

``` r

findit("egen rowmean")
```

``` R
# Average available values across columns [tidystata]
Stata: egen z = rowmean(x y)
R:     mutate(data, z = row_mean(x, y))

# 70 broader egen examples. Browse the family: findit(egen)
```

A general query such as `findit(egen)` lists related operations. You can
also enter a complete command, such as `findit("tab sex region, row")`.
See [Coming from
Stata](https://socimh.github.io/tidystata/articles/coming-from-stata.html)
for the full command reference.

## Learn more

tidystata also includes
[`stata_recode()`](https://socimh.github.io/tidystata/reference/stata_recode.md),
[`destring()`](https://socimh.github.io/tidystata/reference/type_conversion.md),
[`encode()`](https://socimh.github.io/tidystata/reference/type_conversion.md),
[`decode()`](https://socimh.github.io/tidystata/reference/type_conversion.md),
[`tostring()`](https://socimh.github.io/tidystata/reference/type_conversion.md),
the `row_*()` and `duplicates_*()` families,
[`stata_lag()`](https://socimh.github.io/tidystata/reference/panel.md),
[`stata_lead()`](https://socimh.github.io/tidystata/reference/panel.md),
[`stata_diff()`](https://socimh.github.io/tidystata/reference/panel.md),
[`corr()`](https://socimh.github.io/tidystata/reference/corr.md),
[`pwcorr()`](https://socimh.github.io/tidystata/reference/corr.md),
[`misstable()`](https://socimh.github.io/tidystata/reference/misstable.md),
[`isid()`](https://socimh.github.io/tidystata/reference/keys.md),
[`stata_merge()`](https://socimh.github.io/tidystata/reference/stata_merge.md),
[`xtile()`](https://socimh.github.io/tidystata/reference/cut.md) and
[`preview()`](https://socimh.github.io/tidystata/reference/preview.md).
See the guides below for examples and output conventions.

- [Getting
  started](https://socimh.github.io/tidystata/articles/getting-started.html):
  a short workflow.
- [Inspect and prepare
  data](https://socimh.github.io/tidystata/articles/inspect-and-prepare.html):
  clean measurements, check keys and combine records.
- [Tabulate and compare
  categories](https://socimh.github.io/tidystata/articles/tabulation.html):
  the [`tab()`](https://socimh.github.io/tidystata/reference/tab.md) and
  [`fre()`](https://socimh.github.io/tidystata/reference/tab.md)
  families.
- [Summarise
  measurements](https://socimh.github.io/tidystata/articles/summary-statistics.html):
  [`summ()`](https://socimh.github.io/tidystata/reference/summ.md),
  [`tabstat()`](https://socimh.github.io/tidystata/reference/summ.md)
  and correlations.
- [Containers and missing
  values](https://socimh.github.io/tidystata/articles/containers-and-missing-values.html):
  return types, grouping and labels.
- [Reference](https://socimh.github.io/tidystata/reference/index.html):
  every function.

## Code of Conduct

Please note that the tidystata project is released with a [Contributor
Code of
Conduct](https://www.contributor-covenant.org/version/2/0/CODE_OF_CONDUCT.html).
By contributing to this project, you agree to abide by its terms.
