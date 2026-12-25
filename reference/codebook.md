# Inspect a dataset's codebook

Inspect the types, observed counts, distinct observed values, and
variable labels of a dataset or selected columns.

## Usage

``` r
codebook(.data, ..., .detail = FALSE)
```

## Arguments

- .data:

  A data frame, tibble, or data.table.

- ...:

  \<[`tidy-select`](https://dplyr.tidyverse.org/reference/dplyr_tidy_select.html)\>
  or
  \<[`data-masking`](https://rlang.r-lib.org/reference/args_data_masking.html)\>
  Columns to select or compute with
  [`select_or_transmute()`](https://socimh.github.io/tidystata/reference/select_or_transmute.md).
  Existing columns, selection helpers, and named expressions can be
  mixed. Omit to include all columns.

- .detail:

  If `TRUE`, add statistics that suit each variable's type, as described
  under Detailed statistics. Defaults to `FALSE`.

## Value

An ungrouped table with one row per selected variable, in selection
order, with `variable`, `type`, `n` (observed values), `miss_n`,
`miss_pct` (0–100), and `unique` (distinct observed values). A `label`
column is included when labels are available. `.detail = TRUE` adds
typed statistic columns after `unique`. The missing percentage is `NA`
for zero rows. Empty or entirely missing columns have zero counts;
selecting no columns returns zero rows with the same schema. The input's
data.frame, tibble, or data.table container and supported preview
settings are preserved; other subclasses are not reconstructed.

## Details

The default is a short table that is easy to filter and join, similar to
Stata's `codebook, compact`. Use `.detail = TRUE` for statistics closer
to Stata's full `codebook`.

**Counting**

- Counts ignore existing groups. Data are ungrouped before selection, so
  grouping columns can be omitted. The input data remain unchanged.

- Missing values, including empty strings, `NaN`, tagged missing values,
  and SPSS user-missing values, are excluded.

- List columns count distinct elements without flattening; `NULL` and
  empty elements are included. Matrix and nested data-frame columns
  count complete rows, excluding rows with missing cells.

**Labels and types**

- Variable labels come from the `label` attribute, not value labels.
  Unlabelled variables receive `NA` when a label column is present.

- Units are appended to `type` when available.

**Detailed statistics**

With `.detail = TRUE`, each statistic has its own typed column, and
columns for variable types that do not occur are omitted. A statistic
that does not apply to a variable is `NA`. All statistics exclude
missing observations.

- Numeric variables: `mean`, `sd`, `min`, `median` and `max`.

- Factors, haven-labelled variables and strings: the most frequent value
  (`top`) and its count (`top_n`). Ties use the first value in category
  order.

- Strings: the number of empty strings (`empty`), and the shortest and
  longest observed length (`min_length`, `max_length`).

- Logical variables: counts and percentages of observed rows (`true_n`,
  `false_n`, `true_pct`, `false_pct`).

- Dates and datetimes: separate ranges (`date_min`, `date_max`,
  `datetime_min`, `datetime_max`). Datetimes display in the time zone of
  the data, or in UTC when the variables use different zones.

Other types show only the standard columns.

**Parallel processing**

Wide integer data can use OpenMP when available. The default uses one
thread; `options(tidystata.threads)` accepts whole numbers from one
through six, as described in
[`summ()`](https://socimh.github.io/tidystata/reference/summ.md).
Invalid settings use one thread with a warning once per session.

## See also

[`ds()`](https://socimh.github.io/tidystata/reference/names.md),
[`variables()`](https://socimh.github.io/tidystata/reference/variables.md),
[`browse()`](https://socimh.github.io/tidystata/reference/browse.md)

Other inspection functions:
[`browse()`](https://socimh.github.io/tidystata/reference/browse.md),
[`misstable()`](https://socimh.github.io/tidystata/reference/misstable.md),
[`names`](https://socimh.github.io/tidystata/reference/names.md),
[`var_type()`](https://socimh.github.io/tidystata/reference/var_type.md),
[`variables()`](https://socimh.github.io/tidystata/reference/variables.md)

## Examples

``` r
# All variables
codebook(lifeexp)
#> # A tibble: 6 × 7
#>   variable  label                    type             n miss_n miss_pct unique
#>   <chr>     <chr>                    <chr>        <int>  <int>    <dbl>  <int>
#> 1 region    Region                   double+label    68      0     0         3
#> 2 country   Country                  character       68      0     0        68
#> 3 popgrowth Avg. annual % growth     double          68      0     0        32
#> 4 lexp      Life expectancy at birth double          68      0     0        20
#> 5 gnppc     GNP per capita           double          67      1     1.47     64
#> 6 safewater Safe water               double          54     14    20.6      32

# Add statistics for each variable's type
codebook(lifeexp, .detail = TRUE)
#> # A tibble: 6 × 17
#>   variable  label      type      n miss_n miss_pct unique     mean      sd   min
#>   <chr>     <chr>      <chr> <int>  <int>    <dbl>  <int>    <dbl>   <dbl> <dbl>
#> 1 region    Region     doub…    68      0     0         3   NA     NA       NA  
#> 2 country   Country    char…    68      0     0        68   NA     NA       NA  
#> 3 popgrowth Avg. annu… doub…    68      0     0        32    0.553  1.06e0  -2.5
#> 4 lexp      Life expe… doub…    68      0     0        20   71.7    5.16e0  57  
#> 5 gnppc     GNP per c… doub…    67      1     1.47     64 9137.     1.15e4 170  
#> 6 safewater Safe water doub…    54     14    20.6      32   77.2    2.06e1  36  
#> # ℹ 7 more variables: median <dbl>, max <dbl>, top <chr>, top_n <int>,
#> #   empty <int>, min_length <int>, max_length <int>

# Selected variables
codebook(lifeexp, 1:4)
#> # A tibble: 4 × 7
#>   variable  label                    type             n miss_n miss_pct unique
#>   <chr>     <chr>                    <chr>        <int>  <int>    <dbl>  <int>
#> 1 region    Region                   double+label    68      0        0      3
#> 2 country   Country                  character       68      0        0     68
#> 3 popgrowth Avg. annual % growth     double          68      0        0     32
#> 4 lexp      Life expectancy at birth double          68      0        0     20

codebook(lifeexp, where(is.numeric))
#> # A tibble: 5 × 7
#>   variable  label                    type             n miss_n miss_pct unique
#>   <chr>     <chr>                    <chr>        <int>  <int>    <dbl>  <int>
#> 1 region    Region                   double+label    68      0     0         3
#> 2 popgrowth Avg. annual % growth     double          68      0     0        32
#> 3 lexp      Life expectancy at birth double          68      0     0        20
#> 4 gnppc     GNP per capita           double          67      1     1.47     64
#> 5 safewater Safe water               double          54     14    20.6      32

# Inspect an existing column alongside a computed column
codebook(lifeexp, country, gnppc_thousands = gnppc / 1000)
#> # A tibble: 2 × 7
#>   variable        label          type          n miss_n miss_pct unique
#>   <chr>           <chr>          <chr>     <int>  <int>    <dbl>  <int>
#> 1 country         Country        character    68      0     0        68
#> 2 gnppc_thousands GNP per capita double       67      1     1.47     64

starwars <- dplyr::starwars
codebook(starwars, films:starships)
#> # A tibble: 3 × 6
#>   variable  type      n miss_n miss_pct unique
#>   <chr>     <chr> <int>  <int>    <dbl>  <int>
#> 1 films     list     87      0        0     24
#> 2 vehicles  list     87      0        0     11
#> 3 starships list     87      0        0     16

codebook(starwars, ends_with("color"))
#> # A tibble: 3 × 6
#>   variable   type          n miss_n miss_pct unique
#>   <chr>      <chr>     <int>  <int>    <dbl>  <int>
#> 1 hair_color character    82      5     5.75     11
#> 2 skin_color character    87      0     0        31
#> 3 eye_color  character    87      0     0        15
```
