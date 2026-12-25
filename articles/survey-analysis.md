# Analyse complex surveys with survey and srvyr

What share of respondents chose option 1, and how precise is that
estimate? Use tidystata to inspect the responses and check the weighted
counts. Use **survey** or its tidy interface **srvyr** for standard
errors and confidence intervals that account for clustering and
stratification.

The inspection examples run with tidystata. The inference examples are
shown as code so this guide builds without either external package. To
run them yourself, install `survey` and `srvyr` from CRAN and follow the
examples in order.

## Check the estimation sample

In this small teaching survey, each row represents a respondent. The
sampling weight is `w`, the primary sampling unit is `psu`, and `arm`
identifies a study group. The artificial score makes the arithmetic easy
to check.

``` r

library(tidystata)

responses <- data.frame(
  choice  = c(2, 1, 1, 2, 1, 2, NA, 1, 2, NA),
  arm     = c(1, 1, 1, 2, 1, 2, 2, 2, 2, NA),
  score   = 1:10,
  w       = c(5, rep(1, 9)),
  psu     = c(1, 1, 2, 2, 3, 3, 4, 4, 5, 6),
  stratum = c(1, 1, 1, 1, 2, 2, 2, 2, 2, 2)
)

codebook(responses)
```

    ##   variable    type  n miss_n miss_pct unique
    ## 1   choice  double  8      2       20      2
    ## 2      arm  double  9      1       10      2
    ## 3    score integer 10      0        0     10
    ## 4        w  double 10      0        0      2
    ## 5      psu  double 10      0        0      6
    ## 6  stratum  double 10      0        0      2

``` r

misstable(responses, choice, arm, .patterns = TRUE)
```

    ##   choice arm n percent
    ## 1      1   1 8      80
    ## 2      0   1 1      10
    ## 3      0   0 1      10

For this comparison we use the same eight complete records for **every**
estimate, including the means. This excludes the only observation in PSU
6. The remaining five PSUs in two strata give three design degrees of
freedom. This choice reproduces the example below. In an actual study,
choose the estimation sample for each question and check the survey
documentation before excluding records.

``` r

sample8 <- dplyr::filter(responses, !is.na(choice), !is.na(arm))
fre2(sample8, choice, arm, .wt = w)
```

    ##   choice \\ arm 1 2 total
    ## 1             1 3 1     4
    ## 2             2 5 3     8
    ## 3         total 8 4    12

The weights sum to 12. Three weighted observations are in the first
cell. The count check uses the supplied weights directly. Neither `.wt`
nor `.wt_type = "analytic"` tells tidystata which observations share a
PSU.

## Declare the design once

``` r

library(srvyr)

design <- as_survey_design(
  sample8, ids = psu, strata = stratum, weights = w, nest = TRUE
)
survey::degf(design)
```

The same design works with survey’s formula interface. For example, the
weighted mean score is 3.5 with a design-based standard error of 1.1719.
Use the design degrees of freedom for a t interval.

``` r

overall <- survey::svymean(~score, design)
overall
stats::confint(overall, df = survey::degf(design))
```

## Compare groups and estimate a subpopulation

``` r

means <- design |>
  group_by(arm) |>
  summarise(avg = survey_mean(score, vartype = c("se", "ci")))
means

arm1 <- design |>
  filter(arm == 1) |>
  summarise(avg = survey_mean(score, vartype = c("se", "ci"),
                              df = survey::degf(design)))
arm1
```

The two arm means are 1.875 and 6.75. The second call estimates the
first arm as a domain of the original design. Filter the **design** for
this step. Rebuilding a design from the rows of arm 1 alone would
discard sampling information. Here the domain estimate has SE 0.7772 and
uses the three degrees of freedom from the full estimation sample.

## Choose the denominator

For one variable, group by the response and estimate each category’s
share. The logit transform of the estimated proportion (`"xlogit"`)
matches the interval method in this Stata comparison.

``` r

one <- design |>
  group_by(choice) |>
  summarise(p = survey_prop(vartype = c("se", "ci"), proportion = TRUE,
                            prop_method = "xlogit"))
one
```

For two variables, `interact()` treats each combination as one category.
With separate grouping variables, the last variable varies within the
preceding group. Swapping the order changes the denominator.

``` r

cells <- design |>
  group_by(interact(choice, arm)) |>
  summarise(p = survey_prop(vartype = c("se", "ci"), proportion = TRUE,
                            prop_method = "xlogit"))
cells

rows <- design |>
  group_by(choice, arm) |>
  summarise(p = survey_prop(vartype = c("se", "ci"), proportion = TRUE,
                            prop_method = "xlogit"), .groups = "drop")
rows

columns <- design |>
  group_by(arm, choice) |>
  summarise(p = survey_prop(vartype = c("se", "ci"), proportion = TRUE,
                            prop_method = "xlogit"), .groups = "drop")
columns
```

For choice 1 in arm 1, the numerator stays at 3. The proportions and
standard errors below are on the 0–1 scale. Multiply by 100 for the
percentage scale used by `tab2(.pct = ...)`.

| Denominator   | Calculation | Proportion |     SE | 95% interval  |
|:--------------|------------:|-----------:|-------:|:--------------|
| All responses |        3/12 |      0.250 | 0.1042 | 0.0538–0.6614 |
| Choice 1      |         3/4 |      0.750 | 0.2253 | 0.0614–0.9928 |
| Arm 1         |         3/8 |      0.375 | 0.2471 | 0.0205–0.9449 |

For a design-adjusted test of association, use the second-order
Rao–Scott F test. The ordinary Pearson test in
[`tab2()`](https://socimh.github.io/tidystata/reference/tab.md) assumes
a different sampling process.

``` r

association <- survey::svychisq(~choice + arm, design, statistic = "F")
association
```

The example gives F(1, 3) = 0.0851 and p = 0.7895. With only three
design degrees of freedom, the wide intervals are a reminder of how
little information this example contains.

## Check the same estimates in Stata

Starting with the ten rows in `responses`, run the following commands.

``` stata
drop if missing(choice, arm)
svyset psu [pw=w], strata(stratum)
svy: mean score
svy: mean score, over(arm)
svy, subpop(if arm == 1): mean score
svy: tabulate choice, se ci
svy: tabulate choice arm, cell se ci
svy: tabulate choice arm, row se ci
svy: tabulate choice arm, column se ci
svy: tabulate choice arm, pearson
```

For another dataset, check the estimation sample, design degrees of
freedom, strata with a single PSU, and interval method before comparing
results. See [Stata’s survey
tables](https://www.stata.com/manuals/svysvytabulatetwoway.pdf) and [the
srvyr manual on CRAN](https://cran.r-project.org/package=srvyr).

``` r

findit("svy: tabulate choice arm, row se ci")
```

    ## # Survey row proportions with SEs and 95% intervals [srvyr]
    ## Stata: svy: tabulate choice arm, row se ci
    ## R:     design |> dplyr::group_by(choice, arm) |> dplyr::summarise(p = srvyr::survey_prop(vartype = c("se", "ci"), proportion = TRUE, prop_method = "xlogit"), .groups = "drop")
    ## # Note: Use the srvyr design from svyset on the same complete estimation sample. Proportions are on the 0-1 scale. For domains, filter the design after declaring it.
    ## 
    ## # 32 broader svy examples. Browse the family: findit(svy)
