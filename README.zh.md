# tidystata

[![Lifecycle:
stable](https://img.shields.io/badge/lifecycle-stable-brightgreen.svg)](https://lifecycle.r-lib.org/articles/stages.html#stable)
[![CRAN
status](https://www.r-pkg.org/badges/version/tidystata)](https://CRAN.R-project.org/package=tidystata)
[![R-CMD-check](https://github.com/socimh/tidystata/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/socimh/tidystata/actions/workflows/R-CMD-check.yaml)

[English](https://github.com/socimh/tidystata/blob/master/README.md)

[tidystata](https://socimh.github.io/tidystata/) 提供简洁的 R
命令，可以查看变量、汇总统计、列频数表和生成新变量。用 tidyselect
选择变量，用 `.by` 分组计算。生成的表格可以继续用于筛选、合并和绘图。

## 安装

以下示例需要 tidystata **0.5.0** 或更高版本，可以用
`packageVersion("tidystata")` 查看当前版本。 旧版可能把 `.missing` 和
`.min_n` 等新参数当作数据列，导致计算结果改变而不发出警告。

**[CRAN](https://CRAN.R-project.org/package=tidystata) 正式版**

``` r

install.packages("tidystata")
```

**GitHub 开发版**

``` r

# install.packages("pak")
pak::pak("socimh/tidystata")
```

不同开发版本可能共用同一版本号。用 `.min_n`
计算量表得分前，请先确认当前安装的版本支持这一参数。

``` r

stopifnot(".min_n" %in% names(formals(tidystata::row_mean)))
```

## 核心函数

``` r

library(tidystata)
library(dplyr)
```

### codebook()：描述每个变量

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
默认显示缺失值数量和百分比。使用 `codebook(lifeexp, .detail = TRUE)`
按变量类型增加相应的统计量。

### summ()：汇总统计

`lexp:safewater` 选择从 `lexp` 到 `safewater`
的三个连续变量，包括两端。也可以使用
[`ends_with()`](https://tidyselect.r-lib.org/reference/starts_with.html)、[`matches()`](https://tidyselect.r-lib.org/reference/starts_with.html)
等 tidyselect 函数。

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

### tab()、tab1() 和 tab2()：频数表

用 `lifeexp` 中的地区和一个新类别作比较：预期寿命是否达到 70
岁。`region:lexp_70` 选择这两列。

[`tab()`](https://socimh.github.io/tidystata/reference/tab.md)
统计每种实际出现的组合的频数，并给出百分比。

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

[`tab1()`](https://socimh.github.io/tidystata/reference/tab.md)
返回一个命名列表，为每个变量分别生成频数表。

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

[`tab2()`](https://socimh.github.io/tidystata/reference/tab.md)
将联合频数排列成交叉表，地区为行，预期寿命类别为列。 使用
`fre2(lifeexp_tab, region, lexp_70, .pct = "row")` 查看行百分比。 用
`.drop = FALSE` 保留未出现的类别，用 `.exact = TRUE`
对二乘二列联表进行精确检验。 对于多选题，`mrtab(d, q1:q5)`
分别计算占受访者和占全部选择次数的百分比。
默认只统计至少选择一项的受访者。若要计入已作答但未选择任何选项的人，请设置
`.include = TRUE`。

[`tab()`](https://socimh.github.io/tidystata/reference/tab.md) 和
[`tab2()`](https://socimh.github.io/tidystata/reference/tab.md)
默认保留缺失回答。设置 `.missing = FALSE`
仅统计完整观测。频数权重必须是整数，权重为零的观测不参与计算。

``` r

tab2(lifeexp_tab, region:lexp_70)
#> # A tibble: 3 x 3
#>   `region \\ lexp_70`  `FALSE` `TRUE`
#>   <dbl+lbl>              <int>  <int>
#> 1 1 [Europe & C. Asia]      12     32
#> 2 2 [North America]          6      8
#> 3 3 [South America]          3      7
```

也可以对连续变量制表。当不同取值较多时，用
[`print_interval()`](https://socimh.github.io/tidystata/reference/special-print.md)
查看等间隔选取的行，或用
[`print_headtail()`](https://socimh.github.io/tidystata/reference/special-print.md)
查看开头和结尾。这些函数只缩短显示内容，仍保留完整的频数表。

``` r

tab(lifeexp, lexp) |> print_interval(n = 6)
#> # A tibble: 20 x 6
#>     lexp     n percent    cum valid valid_cum
#>    <dbl> <int>   <dbl>  <dbl> <dbl>     <dbl>
#>  1    57     1    1.47   1.47  1.47      1.47
#>  5    64     3    4.41  11.8   4.41     11.8 
#>  9    68     3    4.41  25     4.41     25   
#> 12    71     6    8.82  47.1   8.82     47.1 
#> 16    75     4    5.88  72.1   5.88     72.1 
#> 20    79     6    8.82 100     8.82    100   
#> # ... 14 rows omitted between displayed positions; use print(x, n = Inf) to
#> # show all rows.
```

## 兼容性

从 0.5.0 版开始，更新 tidystata
后，原有代码应当可以继续运行。函数名、参数名、默认值和结果列名保持不变。
如果确实需要替换，旧写法会继续可用并给出警告，至少保留一个版本。对错误结果的修正会列在[更新日志](https://socimh.github.io/tidystata/news/)中。

部分操作沿用 Stata 的计算约定。频数表默认保留缺失回答，对应
`tabulate, missing`。[`summ()`](https://socimh.github.io/tidystata/reference/summ.md)
返回未经缩放的中位绝对偏差，与 `egen mad()` 一致。可以用
[`varlist()`](https://socimh.github.io/tidystata/reference/varlist.md)
按 Stata 的变量列表语法选列。

[`findit()`](https://socimh.github.io/tidystata/reference/findit.md) 为
Stata 命令推荐对应的 R 函数。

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

一般查询（如 `findit(egen)`）会列出相关操作。也可以直接输入完整的命令，
例如 `findit("tab sex region, row")`。完整的命令对照表请参阅 [从 Stata
转向
R](https://socimh.github.io/tidystata/articles/coming-from-stata-zh.html)。

## 了解更多

tidystata 还提供
[`stata_recode()`](https://socimh.github.io/tidystata/reference/stata_recode.md)、[`destring()`](https://socimh.github.io/tidystata/reference/type_conversion.md)、[`encode()`](https://socimh.github.io/tidystata/reference/type_conversion.md)、[`decode()`](https://socimh.github.io/tidystata/reference/type_conversion.md)、[`tostring()`](https://socimh.github.io/tidystata/reference/type_conversion.md)、`row_*()`
和 `duplicates_*()`
系列、[`stata_lag()`](https://socimh.github.io/tidystata/reference/panel.md)、[`stata_lead()`](https://socimh.github.io/tidystata/reference/panel.md)、[`stata_diff()`](https://socimh.github.io/tidystata/reference/panel.md)、[`corr()`](https://socimh.github.io/tidystata/reference/corr.md)、[`pwcorr()`](https://socimh.github.io/tidystata/reference/corr.md)、[`misstable()`](https://socimh.github.io/tidystata/reference/misstable.md)、[`isid()`](https://socimh.github.io/tidystata/reference/keys.md)、[`stata_merge()`](https://socimh.github.io/tidystata/reference/stata_merge.md)、[`xtile()`](https://socimh.github.io/tidystata/reference/cut.md)
和
[`preview()`](https://socimh.github.io/tidystata/reference/preview.md)。示例和输出约定见以下指南（英文）。

- [Getting
  started](https://socimh.github.io/tidystata/articles/getting-started.html)：简短的工作流程。
- [Inspect and prepare
  data](https://socimh.github.io/tidystata/articles/inspect-and-prepare.html)：清理变量、检查标识符与合并记录。
- [Tabulate and compare
  categories](https://socimh.github.io/tidystata/articles/tabulation.html)：[`tab()`](https://socimh.github.io/tidystata/reference/tab.md)
  与 [`fre()`](https://socimh.github.io/tidystata/reference/tab.md)
  系列。
- [Summarise
  measurements](https://socimh.github.io/tidystata/articles/summary-statistics.html)：[`summ()`](https://socimh.github.io/tidystata/reference/summ.md)、[`tabstat()`](https://socimh.github.io/tidystata/reference/summ.md)
  与相关分析。
- [Containers and missing
  values](https://socimh.github.io/tidystata/articles/containers-and-missing-values.html)：返回类型、分组和标签。
- [Reference](https://socimh.github.io/tidystata/reference/index.html)：全部函数。

## 行为准则

tidystata
项目遵循[贡献者行为准则](https://www.contributor-covenant.org/version/2/0/CODE_OF_CONDUCT.html)。参与本项目即表示你同意遵守其中的条款。
