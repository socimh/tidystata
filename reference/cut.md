# Cut a numeric vector into groups

Group numeric values using quantiles, equal widths, or chosen cutpoints:

- `cut_quantile()` (`xtile()`): Create `n` quantile groups, following
  Stata's `xtile`.

- `cut_length()`: Create `n` intervals of equal length. Stata has no
  equal-width command (`egen cut(), group()` is not equal-width).

- `cut_breaks()`: Cut at given cutpoints, like `egen cut(), at()`.

## Usage

``` r
cut_quantile(
  x,
  n = 4,
  labels = NULL,
  method = c("quantile", "rank"),
  wt = NULL
)

xtile(x, n = 4, labels = NULL, method = c("quantile", "rank"), wt = NULL)

cut_length(x, n = 4, labels = NULL)

cut_breaks(x, breaks = NULL, labels = TRUE, right = FALSE)
```

## Arguments

- x:

  A numeric vector. `cut_quantile()` also accepts logical vectors,
  treated as 0/1. SPSS user-missing codes and ranges are omitted.
  Convert `integer64` inputs and cutpoints explicitly to ordinary
  numeric values first.

- n:

  Number of groups or intervals, as a positive integer. Defaults to 4.

- labels:

  With explicit boundaries and `right = FALSE`, `NULL` returns lower
  boundaries, `FALSE` returns zero-based integer codes (`icodes`), and
  `TRUE` (the default for `cut_breaks()`) returns ordered interval
  labels. Other modes use one-based codes with `FALSE` and interval
  labels by default, except for grouped quantiles. A character vector
  supplies labels for the effective groups.

- method:

  For `cut_quantile()`, quantile boundaries (`"quantile"`, the default)
  or balanced rank groups (`"rank"`, with no Stata counterpart). Rank
  groups may split ties, breaking them by original position. They differ
  in size by at most one; earlier groups get extra rows.

- wt:

  Optional finite, non-negative weights for `cut_quantile()`, one per
  element of `x` or a scalar recycled to its length, like Stata's
  `xtile ... [aweight = w]`. Cutpoints follow Stata's weighted
  percentile rule. Zero or missing weights give missing codes. Weights
  are unavailable with `method = "rank"`.

- breaks:

  For `cut_breaks()`, two or more strictly increasing boundaries define
  the covered range. A single number is an interior cutpoint. `NULL`
  uses the median as an interior cutpoint.

- right:

  The default `FALSE` with explicit boundaries uses `a <= x < b`, as in
  Stata's `egen cut(), at()`. The `TRUE` extension uses right-closed
  intervals spanning the data, including the minimum.

## Value

An ordered factor of interval labels by default. Integer codes with
`labels = FALSE` or in grouped quantile mode, and numeric lower
endpoints with `labels = NULL` for explicit left-closed boundaries.
Missing positions are preserved.

## Details

**Quantile and rank groups**

In quantile mode, `cut_quantile()` uses Stata's percentiles at
`1/n, 2/n, ...` (see
[`summ()`](https://socimh.github.io/tidystata/reference/summ.md)). Each
value joins the first group whose cutpoint is at least that value. Equal
values stay together; different values may share a group. Ties can leave
empty groups, whose codes are skipped (for example 1, 3, 4), with a
warning. Factor levels contain only occupied groups.

Rank mode omits missing values while ranking and restores their missing
output positions afterward. If `n` exceeds the observed count, it warns
and uses one group per observation.

**Labels and grouped use**

Quantile labels describe contiguous intervals, such as `"[0,0]"` and
`"(0,1]"`; rank labels run from `"1"` to the effective group count.
Custom labels must match the effective number of groups. Interval labels
always use a decimal point, regardless of `options(OutDec)`, to avoid
ambiguity with commas.

Inside grouped
[`dplyr::mutate()`](https://dplyr.tidyverse.org/reference/mutate.html),
each group has its own cutpoints and labels. Because those labels cannot
be combined, `cut_quantile()` defaults to integer codes, like Stata's
`xtile, by()`; `labels = TRUE` requests labels explicitly.
`cut_length()` and the single-cutpoint convenience in `cut_breaks()`
produce ordered factors by default. Their levels can differ by group and
then cannot be combined; use `labels = FALSE` for integer codes.

**Limits and interval endpoints**

Quantile mode accepts 2 through the input length plus one groups. When
weighted, the limit counts rows with positive weights. As in Stata,
missing measurements can count toward the limit but receive no group
code and do not enter the cutpoint calculation. A constant occupies
group 1. Empty and all-missing quantile inputs are rejected.
`cut_length()` and `cut_breaks()` also reject all-missing inputs, even
with explicit boundaries, including an all-missing group in grouped
[`dplyr::mutate()`](https://dplyr.tidyverse.org/reference/mutate.html).
Equal-width intervals require finite, varying values. With explicit
left-closed boundaries, values below the first boundary or at or above
the final boundary receive missing results.

## See also

Other variable generation functions:
[`as_dummy()`](https://socimh.github.io/tidystata/reference/as_dummy.md),
[`panel`](https://socimh.github.io/tidystata/reference/panel.md),
[`row_egen`](https://socimh.github.io/tidystata/reference/row_egen.md),
[`stata_recode()`](https://socimh.github.io/tidystata/reference/stata_recode.md),
[`std()`](https://socimh.github.io/tidystata/reference/std.md)

## Examples

``` r
cut_quantile(1:20)
#>  [1] [1,5.5]     [1,5.5]     [1,5.5]     [1,5.5]     [1,5.5]     (5.5,10.5] 
#>  [7] (5.5,10.5]  (5.5,10.5]  (5.5,10.5]  (5.5,10.5]  (10.5,15.5] (10.5,15.5]
#> [13] (10.5,15.5] (10.5,15.5] (10.5,15.5] (15.5,20]   (15.5,20]   (15.5,20]  
#> [19] (15.5,20]   (15.5,20]  
#> Levels: [1,5.5] < (5.5,10.5] < (10.5,15.5] < (15.5,20]

cut_length(1:20)
#>  [1] [1,5.75)    [1,5.75)    [1,5.75)    [1,5.75)    [1,5.75)    [5.75,10.5)
#>  [7] [5.75,10.5) [5.75,10.5) [5.75,10.5) [5.75,10.5) [10.5,15.2) [10.5,15.2)
#> [13] [10.5,15.2) [10.5,15.2) [10.5,15.2) [15.2,20]   [15.2,20]   [15.2,20]  
#> [19] [15.2,20]   [15.2,20]  
#> Levels: [1,5.75) < [5.75,10.5) < [10.5,15.2) < [15.2,20]

cut_breaks(1:20, breaks = c(5, 10, 15))
#>  [1] <NA>    <NA>    <NA>    <NA>    [5,10)  [5,10)  [5,10)  [5,10)  [5,10) 
#> [10] [10,15) [10,15) [10,15) [10,15) [10,15) <NA>    <NA>    <NA>    <NA>   
#> [19] <NA>    <NA>   
#> Levels: [5,10) < [10,15)
cut_breaks(1:20, breaks = c(5, 10, 15), labels = FALSE)
#>  [1] NA NA NA NA  0  0  0  0  0  1  1  1  1  1 NA NA NA NA NA NA

cut_breaks(1:20, breaks = 10)
#>  [1] [1,10)  [1,10)  [1,10)  [1,10)  [1,10)  [1,10)  [1,10)  [1,10)  [1,10) 
#> [10] [10,20] [10,20] [10,20] [10,20] [10,20] [10,20] [10,20] [10,20] [10,20]
#> [19] [10,20] [10,20]
#> Levels: [1,10) < [10,20]
```
