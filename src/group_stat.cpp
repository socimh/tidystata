#include "cpp11.hpp"
#include "cpp11/doubles.hpp"
#include "cpp11/integers.hpp"
#include "cpp11/list.hpp"
#include "numeric_view.h"
#include "threads.h"
#include "summary_math.h"
#include "r_math.h"
#include <Rmath.h>
#include <algorithm>
#include <cfloat>
#include <climits>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <string>
#include <unordered_map>
#include <vector>

using namespace cpp11;
namespace writable = cpp11::writable;

namespace {

double summary_sum(long double x)
{
    return x > DBL_MAX ? R_PosInf : x < -DBL_MAX ? R_NegInf : static_cast<double>(x);
}

// A total order, including deviations such as Inf - Inf. Equal values keep
// their input order, including signed zero and weighted percentile ties.
bool summary_less(double a, double b)
{
    if (ISNAN(a)) return false;
    if (ISNAN(b)) return true;
    return a < b;
}

double summary_midpoint(double a, double b)
{
    const double midpoint = (a + b) / 2;
    return std::isinf(midpoint) && std::isfinite(a) && std::isfinite(b) ?
        a / 2 + b / 2 : midpoint;
}

double summary_median(const std::vector<double>& sorted)
{
    if (sorted.empty() || ISNAN(sorted.back())) return NA_REAL;
    const size_t mid = sorted.size() / 2;
    if (sorted.size() % 2) return sorted[mid];
    // median() uses mean() for its two middle observations.
    bool reusable;
    return summary_mean(std::vector<double>{sorted[mid - 1], sorted[mid]}, reusable);
}

// Survey codes and rounded amounts often occupy a small integer range.
// Keep the stable sort for nonintegers and for ties with distinct zero signs.
bool summary_counting_sort(std::vector<double>& values)
{
    int low = INT_MAX, high = INT_MIN;
    for (double value : values) {
        if (!(value >= INT_MIN && value <= INT_MAX) ||
            value != std::trunc(value) || (value == 0 && std::signbit(value))) {
            return false;
        }
        const int key = static_cast<int>(value);
        low = std::min(low, key);
        high = std::max(high, key);
    }
    const int64_t width = static_cast<int64_t>(high) - low + 1;
    if (width > 262144 || static_cast<size_t>(width) > values.size()) return false;
    std::vector<size_t> counts(static_cast<size_t>(width));
    for (double value : values) ++counts[static_cast<int>(value) - low];
    auto next = values.begin();
    for (size_t i = 0; i < counts.size(); ++i) {
        next = std::fill_n(next, counts[i], low + static_cast<int>(i));
    }
    return true;
}

void summary_sort(std::vector<double>& values, std::vector<double>& scratch)
{
    if (values.size() <= 2048) {
        std::stable_sort(values.begin(), values.end(), summary_less);
        return;
    }
    if (summary_counting_sort(values)) return;
    scratch.resize(values.size());
    for (unsigned shift = 0; shift < 64; shift += 8) {
        size_t offsets[256] = {};
        for (double value : values) ++offsets[(summary_sort_key(value) >> shift) & 255];
        size_t start = 0;
        for (size_t& offset : offsets) {
            const size_t size = offset;
            offset = start;
            start += size;
        }
        for (double value : values) {
            scratch[offsets[(summary_sort_key(value) >> shift) & 255]++] = value;
        }
        values.swap(scratch);
    }
}

const int* summary_rows(SEXP loc, R_xlen_t size)
{
    if (TYPEOF(loc) != INTSXP) stop("Group locations must be integer vectors.");
    const int* rows = INTEGER_RO(loc);
    for (R_xlen_t i = 0; i < Rf_xlength(loc); ++i) {
        if (rows[i] == NA_INTEGER || rows[i] < 1 || rows[i] > size) {
            stop("Group locations must index the input.");
        }
    }
    return rows;
}

struct summary_request {
    std::vector<std::string> names;
    bool mean = false, spread = false, sorted = false, mad = false;
    bool sum = false, minimum = false, maximum = false, median = false, iqr = false;
    summary_request(strings statistics, doubles probs, integers index)
    {
        if (statistics.size() != index.size()) stop("Statistic indices must match.");
        for (R_xlen_t j = 0; j < statistics.size(); ++j) {
            const std::string name = static_cast<std::string>(statistics[j]);
            names.push_back(name);
            if (index[j] == NA_INTEGER || index[j] < 0 || index[j] > probs.size()) {
                stop("Invalid percentile index.");
            }
            mean |= name == "mean" || name == "skew" || name == "kurtosis";
            spread |= name == "sd" || name == "se" || name == "skew" || name == "kurtosis";
            sorted |= index[j] > 0 || name == "median" || name == "mad" || name == "iqr";
            mad |= name == "mad";
            median |= name == "median" || name == "mad";
            iqr |= name == "iqr";
            sum |= name == "sum";
            minimum |= name == "min";
            maximum |= name == "max";
        }
        for (double p : probs) {
            if (!std::isfinite(p) || p < 0 || p > 1) stop("Invalid percentile probability.");
        }
    }
};

double summary_quantile(const std::vector<double>& sorted, double p, bool grouped)
{
    if (sorted.empty()) return NA_REAL;
    if (p <= 0) return sorted.front();
    if (p >= 1) return sorted.back();
    const double target = sorted.size() * p;
    const double tolerance = 2 * DBL_EPSILON * sorted.size();
    if (grouped) {
        const double whole = std::nearbyint(target);
        const bool exact = std::fabs(target - whole) <= tolerance &&
            whole >= 1 && whole < sorted.size();
        const size_t position = static_cast<size_t>(exact ? whole - 1 : std::floor(target));
        return exact ? summary_midpoint(sorted[position], sorted[position + 1]) : sorted[position];
    }
    // Match the first cumulative weight within tolerance, as weighted_quantile().
    const double first = std::max(1.0, std::ceil(target - tolerance));
    if (first < sorted.size() && std::fabs(first - target) <= tolerance) {
        return summary_midpoint(sorted[static_cast<size_t>(first) - 1],
                                sorted[static_cast<size_t>(first)]);
    }
    const size_t above = static_cast<size_t>(std::floor(target));
    if (above >= sorted.size()) stop("subscript out of bounds");
    return sorted[above];
}

} // namespace

// Short survey columns share one set of scratch buffers per worker. Keep
// integer means separate from the corrected double center used for SD.
[[cpp11::register]] writable::list integer_profiles(list columns, bool full)
{
    const R_xlen_t width = columns.size();
    if (!width) stop("Expected at least one column.");
    const R_xlen_t rows = Rf_xlength(VECTOR_ELT(columns, 0));
    if (rows > 4096) stop("Expected short survey columns.");
    std::vector<const int*> inputs;
    for (R_xlen_t j = 0; j < width; ++j) {
        SEXP x = VECTOR_ELT(columns, j);
        if (TYPEOF(x) != INTSXP || Rf_xlength(x) != rows) stop("Invalid integer column.");
        inputs.push_back(INTEGER_RO(x));
    }
    writable::integers n(width), distinct(width);
    int* count = INTEGER(n);
    int* unique = INTEGER(distinct);
    writable::list result(full ? 7 : 2);
    result[0] = n;
    result[1] = distinct;
    double* stats[5];
    if (full) {
        for (int k = 0; k < 5; ++k) {
            result[k + 2] = writable::doubles(width);
            stats[k] = REAL(VECTOR_ELT(result, k + 2));
        }
    }
    const int threads = stata_threads(rows * width);
    std::vector<std::vector<double>> scratch(threads), tables(threads);
    for (auto& x : scratch) x.reserve(rows);
    for (auto& table : tables) table.reserve(8192);
    stata_for(width, threads, [&](R_xlen_t j, int worker) {
        auto& x = scratch[worker];
        x.clear();
        long double sum = 0;
        for (R_xlen_t i = 0; i < rows; ++i) {
            const int value = inputs[j][i];
            if (value == NA_INTEGER) continue;
            x.push_back(value);
            if (full) sum += value;
        }
        count[j] = static_cast<int>(x.size());
        unique[j] = summary_distinct(x, tables[worker]);
        if (!full) return;
        if (x.empty()) {
            for (auto column : stats) column[j] = NA_REAL;
            return;
        }
        stats[0][j] = static_cast<double>(sum / x.size());
        stats[1][j] = summary_sd(x);
        std::sort(x.begin(), x.end());
        stats[2][j] = x.front();
        const size_t mid = x.size() / 2;
        // Two int32 values and their midpoint are exactly representable.
        stats[3][j] = x.size() % 2 ? x[mid] : (x[mid - 1] + x[mid]) / 2;
        stats[4][j] = x.back();
    });
    return result;
}

// Preserve row order and share complete groups with the original locations.
[[cpp11::register]] writable::list group_observed_rows(list locs, logicals missing)
{
    writable::list out(locs.size());
    const int* mask = LOGICAL_RO(missing);
    std::vector<int> kept;
    for (R_xlen_t g = 0; g < locs.size(); ++g) {
        if (g % 256 == 0) check_user_interrupt();
        SEXP loc = VECTOR_ELT(locs, g);
        const int* rows = summary_rows(loc, missing.size());
        const R_xlen_t size = Rf_xlength(loc);
        R_xlen_t first = 0;
        while (first < size && !mask[rows[first] - 1]) ++first;
        if (first == size) {
            out[g] = loc;
            continue;
        }
        // Write every row and advance only past observed ones, which avoids an
        // unpredictable branch when missing values are scattered.
        if (kept.size() < static_cast<size_t>(size)) kept.resize(size);
        std::copy(rows, rows + first, kept.begin());
        R_xlen_t used = first;
        for (R_xlen_t i = first + 1; i < size; ++i) {
            kept[used] = rows[i];
            used += !mask[rows[i] - 1];
        }
        out[g] = writable::integers(kept.begin(), kept.begin() + used);
    }
    return out;
}

// Only observed row locations enter these kernels. R retains raw metadata,
// nonnumeric counts and restoration; scratch is reused between groups.
[[cpp11::register]] writable::list group_summary_dbl(
    SEXP x, list locs, strings statistics, doubles probs, integers quantile_index, bool grouped)
{
    summary_request request(statistics, probs, quantile_index);
    writable::list out(statistics.size());
    for (R_xlen_t j = 0; j < statistics.size(); ++j) {
        out[j] = writable::doubles(locs.size());
    }
    // Logical and integer input is read in place rather than copied by R.
    const numeric_view values(x);
    const R_xlen_t size = Rf_xlength(x);
    std::vector<double> observed, sorted, deviation, scratch;
    for (R_xlen_t g = 0; g < locs.size(); ++g) {
        if (g % 256 == 0) check_user_interrupt();
        SEXP loc = VECTOR_ELT(locs, g);
        const int* rows = summary_rows(loc, size);
        const R_xlen_t n = Rf_xlength(loc);
        observed.resize(n);
        for (R_xlen_t i = 0; i < n; ++i) observed[i] = values[rows[i] - 1];
        // Only a finite original sum uses the same centering steps as sd().
        bool reusable = false;
        const double center = n && request.mean ? summary_mean(observed, reusable) : NA_REAL;
        double spread = NA_REAL;
        if (n && request.spread) {
            spread = reusable ? summary_sd_from_center(observed, center) : summary_sd(observed);
        }
        double population = spread * r_sqrt((static_cast<double>(n) - 1) / n);
        if (population == 0) population = NA_REAL;
        double minimum = R_PosInf, maximum = R_NegInf;
        long double total = 0;
        if (request.sum || request.minimum || request.maximum) {
            for (double value : observed) {
                if (request.sum) total += value;
                if (request.minimum && (value < minimum || ISNAN(value))) minimum = value;
                if (request.maximum && (value > maximum || ISNAN(value))) maximum = value;
            }
        }
        double median = NA_REAL, mad = NA_REAL;
        if (n && request.sorted) {
            sorted.assign(observed.begin(), observed.end());
            summary_sort(sorted, scratch);
            if (request.median) median = summary_median(sorted);
            if (request.mad) {
                deviation.resize(n);
                for (R_xlen_t i = 0; i < n; ++i) deviation[i] = std::fabs(observed[i] - median);
                summary_sort(deviation, scratch);
                mad = summary_median(deviation);
            }
        }
        for (R_xlen_t j = 0; j < statistics.size(); ++j) {
            double result = NA_REAL;
            const std::string& name = request.names[j];
            if (name == "sum") result = summary_sum(total);
            else if (n) {
                if (quantile_index[j]) result = summary_quantile(sorted, probs[quantile_index[j] - 1], grouped);
                else if (name == "mean") result = center;
                else if (name == "sd") result = spread;
                else if (name == "se") result = spread / r_sqrt(static_cast<double>(n));
                else if (name == "min") result = minimum;
                else if (name == "max") result = maximum;
                else if (name == "median") result = median;
                else if (name == "mad") result = mad;
                else if (name == "iqr") result = summary_quantile(sorted, .75, grouped) - summary_quantile(sorted, .25, grouped);
                else if (name == "skew" || name == "kurtosis") {
                    const double power = name == "skew" ? 3 : 4;
                    long double moment = 0;
                    for (double value : observed) {
                        const double term = R_pow(value - center, power);
                        moment += term;
                    }
                    result = summary_sum(moment) / (n * R_pow(population, power));
                }
            }
            REAL(VECTOR_ELT(out, j))[g] = result;
        }
    }
    return out;
}

[[cpp11::register]] writable::integers group_unique_id(integers ids, list locs)
{
    int largest = 0;
    for (int id : ids) {
        if (id == NA_INTEGER || id < 1 || id > ids.size()) stop("Invalid category identity.");
        largest = std::max(largest, id);
    }
    // One stamp per raw identity avoids both a row/group data frame and a
    // separately allocated hash node for each observation in every group.
    std::vector<R_xlen_t> seen(static_cast<size_t>(largest) + 1, -1);
    writable::integers out(locs.size());
    const int* identity = INTEGER_RO(ids);
    for (R_xlen_t g = 0; g < locs.size(); ++g) {
        if (g % 256 == 0) check_user_interrupt();
        SEXP loc = VECTOR_ELT(locs, g);
        const int* rows = summary_rows(loc, ids.size());
        int count = 0;
        for (R_xlen_t i = 0; i < Rf_xlength(loc); ++i) {
            const int id = identity[rows[i] - 1];
            if (seen[id] != g) { seen[id] = g; ++count; }
        }
        out[g] = count;
    }
    return out;
}

namespace {

struct summary_weighted_value {
    double value, raw, probability;
    R_xlen_t order;
};

// entries remain in row order until every reduction is finished. Products,
// residuals and powers round to double before the extended-precision sum.
double summary_weighted_average(const std::vector<summary_weighted_value>& entries,
                                double raw_total, double center, double power)
{
    auto value_of = [=](const summary_weighted_value& entry) {
        if (power == 0) return entry.value;
        return R_pow(entry.value - center, power);
    };
    stata_accumulator total;
    for (const auto& entry : entries) {
        const double term = entry.raw * value_of(entry);
        total.add(term);
    }
    const double numerator = summary_sum(total.value());
    if (std::isfinite(numerator) && std::isfinite(raw_total) && numerator != 0) {
        return numerator / raw_total;
    }
    stata_accumulator normalized;
    for (const auto& entry : entries) {
        const double value = value_of(entry);
        const double term = std::isinf(value) ? value : entry.probability * value;
        normalized.add(term);
    }
    return summary_sum(normalized.value());
}

void summary_weighted_sort(std::vector<summary_weighted_value>& entries,
                           std::vector<double>& cumulative, bool original_ties = false)
{
    std::stable_sort(entries.begin(), entries.end(), [=](const summary_weighted_value& a, const summary_weighted_value& b) {
        if (summary_less(a.value, b.value)) return true;
        if (summary_less(b.value, a.value)) return false;
        return original_ties && a.order < b.order;
    });
    cumulative.resize(entries.size());
    long double total = 0;
    double maximum = 0;
    for (size_t i = 0; i < entries.size(); ++i) {
        total += entries[i].raw;
        maximum = std::max(maximum, entries[i].raw);
        cumulative[i] = summary_sum(total);
    }
    if (total > DBL_MAX) {
        total = 0;
        for (size_t i = 0; i < entries.size(); ++i) {
            const double term = entries[i].raw / maximum;
            total += term;
            cumulative[i] = summary_sum(total);
        }
    }
}

double summary_weighted_quantile(const std::vector<summary_weighted_value>& sorted,
                                 const std::vector<double>& cumulative, double p)
{
    if (sorted.empty()) return NA_REAL;
    if (p <= 0) return sorted.front().value;
    if (p >= 1) return sorted.back().value;
    const double total = cumulative.back();
    const double target = p * total;
    const double tolerance = 1e-7 * total;
    for (size_t i = 0; i < sorted.size(); ++i) {
        if (std::fabs(cumulative[i] - target) <= tolerance) {
            if (i + 1 < sorted.size()) {
                return summary_midpoint(sorted[i].value, sorted[i + 1].value);
            }
            break;
        }
    }
    for (size_t i = 0; i < sorted.size(); ++i) {
        if (cumulative[i] > target) return sorted[i].value;
    }
    stop("subscript out of bounds");
}

} // namespace

// Let R handle recycling, exclusions and diagnostics for exceptional inputs.
[[cpp11::register]] SEXP weights_status(doubles weights, bool frequency)
{
    const double* values = REAL_RO(weights);
    bool fractional = false, zero = false;
    for (R_xlen_t i = 0; i < weights.size(); ++i) {
        const double value = values[i];
        if (!std::isfinite(value) || value < 0) return R_NilValue;
        if (frequency && value != std::trunc(value)) fractional = true;
        if (value == 0) zero = true;
    }
    return writable::logicals({fractional, zero});
}

[[cpp11::register]] writable::list group_weighted_summary_dbl(
    SEXP x, doubles weights, list locs, bool analytic, bool grouped,
    strings statistics, doubles probs, integers quantile_index)
{
    const bool has_values = x != R_NilValue;
    if (has_values && Rf_xlength(x) != weights.size()) {
        stop("Numeric values must match weights.");
    }
    // Without values, read the weights so the view is always valid.
    const numeric_view values(has_values ? x : static_cast<SEXP>(weights));
    const double* raw_weights = REAL_RO(weights);
    summary_request request(statistics, probs, quantile_index);
    writable::list out(statistics.size());
    for (R_xlen_t j = 0; j < statistics.size(); ++j) {
        out[j] = writable::doubles(locs.size());
    }
    std::vector<summary_weighted_value> entries;
    std::vector<double> cumulative, quantiles(probs.size());
    const bool mean_only = has_values && request.names.size() == 1 && request.names[0] == "mean";
    for (R_xlen_t g = 0; g < locs.size(); ++g) {
        if (g % 256 == 0) check_user_interrupt();
        SEXP loc = VECTOR_ELT(locs, g);
        const int* rows = summary_rows(loc, weights.size());
        const R_xlen_t n = Rf_xlength(loc);
        double maximum_weight = 0;
        double minimum_positive = R_PosInf;
        stata_accumulator numerator, denominator;
        for (R_xlen_t i = 0; i < n; ++i) {
            const double w = raw_weights[rows[i] - 1];
            if (!std::isfinite(w) || w < 0) stop("Weights must be finite and nonnegative.");
            maximum_weight = std::max(maximum_weight, w);
            if (mean_only && w > 0) {
                minimum_positive = std::min(minimum_positive, w);
                const double product = w * values[rows[i] - 1];
                numerator.add(product);
                denominator.add(w);
            }
        }
        // Match the direct ratio in summary_weighted_average. Preserve its
        // normalized fallback for cancellation, overflow and weight underflow.
        if (mean_only && maximum_weight > 0 &&
            (!analytic || minimum_positive / maximum_weight >= DBL_MIN)) {
            const double sum = summary_sum(numerator.value());
            const double mass = summary_sum(denominator.value());
            if (std::isfinite(sum) && sum != 0 && std::isfinite(mass)) {
                REAL(VECTOR_ELT(out, 0))[g] = sum / mass;
                continue;
            }
        }
        if (maximum_weight == 0) maximum_weight = 1;
        stata_accumulator mass_sum;
        for (R_xlen_t i = 0; i < n; ++i) {
            const double normalized = raw_weights[rows[i] - 1] / maximum_weight;
            mass_sum.add(normalized);
        }
        const double mass = summary_sum(mass_sum.value());
        entries.clear();
        stata_accumulator raw_sum, value_sum;
        double minimum = R_PosInf, maximum = R_NegInf;
        for (R_xlen_t i = 0; i < n; ++i) {
            const R_xlen_t row = rows[i] - 1;
            const double raw = raw_weights[row];
            const double normalized = raw / maximum_weight;
            // Retain the original support even if analytic scaling underflows.
            if (!(raw > 0)) continue;
            const double probability = normalized / mass;
            const double value = has_values ? values[row] : NA_REAL;
            entries.push_back({value, raw, probability, i});
            raw_sum.add(raw);
            if (request.sum && has_values) {
                const double product = raw * value;
                value_sum.add(product);
            }
            if (has_values) {
                if (value < minimum || ISNAN(value)) minimum = value;
                if (value > maximum || ISNAN(value)) maximum = value;
            }
        }
        const double raw_total = summary_sum(raw_sum.value());
        const double total = analytic ? static_cast<double>(entries.size()) : raw_total;
        const bool has = has_values && n > 0 && total > 0;
        const double center = has && (request.mean || request.spread) ?
            summary_weighted_average(entries, raw_total, 0, 0) : NA_REAL;
        double population = NA_REAL, spread = NA_REAL;
        if (has && request.spread) {
            population = std::isfinite(minimum) && minimum == maximum ? 0.0 :
                r_sqrt(summary_weighted_average(entries, raw_total, center, 2));
            if (total > 1) {
                const double correction = std::isinf(total) ? 1.0 : (total - 1) / total;
                spread = population / r_sqrt(correction);
            } else if (grouped) {
                // The grouped R path divides by an NA correction for totals
                // <= 1, retaining a NaN population. The single/few path
                // explicitly returns NA instead. Preserve both results.
                spread = population / r_sqrt(NA_REAL);
            }
            if (population == 0) population = NA_REAL;
        }
        double skew = NA_REAL, kurtosis = NA_REAL;
        if (has) {
            for (const auto& name : request.names) {
                if (name == "skew") skew = summary_weighted_average(entries, raw_total, center, 3) / R_pow(population, 3);
                if (name == "kurtosis") kurtosis = summary_weighted_average(entries, raw_total, center, 4) / R_pow(population, 4);
            }
        }
        double median = NA_REAL, mad = NA_REAL, iqr = NA_REAL;
        if (has && request.sorted) {
            summary_weighted_sort(entries, cumulative);
            for (R_xlen_t j = 0; j < probs.size(); ++j) {
                quantiles[j] = summary_weighted_quantile(entries, cumulative, probs[j]);
            }
            if (request.median) median = summary_weighted_quantile(entries, cumulative, .5);
            if (request.iqr) iqr = summary_weighted_quantile(entries, cumulative, .75) -
                summary_weighted_quantile(entries, cumulative, .25);
            if (request.mad) {
                for (auto& entry : entries) entry.value = std::fabs(entry.value - median);
                summary_weighted_sort(entries, cumulative, true);
                mad = summary_weighted_quantile(entries, cumulative, .5);
            }
        }
        for (R_xlen_t j = 0; j < statistics.size(); ++j) {
            const std::string& name = request.names[j];
            double result = NA_REAL;
            if (name == "n") result = total;
            else if (name == "sum" && has_values) result = summary_sum(value_sum.value());
            else if (has) {
                if (quantile_index[j]) result = quantiles[quantile_index[j] - 1];
                else if (name == "mean") result = center;
                else if (name == "sd") result = spread;
                else if (name == "se") result = spread / r_sqrt(total);
                else if (name == "min") result = minimum;
                else if (name == "max") result = maximum;
                else if (name == "median") result = median;
                else if (name == "mad") result = mad;
                else if (name == "iqr") result = iqr;
                else if (name == "skew") result = skew;
                else if (name == "kurtosis") result = kurtosis;
            }
            REAL(VECTOR_ELT(out, j))[g] = result;
        }
    }
    return out;
}

// Dense integer/factor keys can be indexed without allocating full-length
// identity codes or row locations. NULL means the range is too sparse.
[[cpp11::register]] SEXP tab_integer_range(SEXP x)
{
    if (TYPEOF(x) != INTSXP && TYPEOF(x) != LGLSXP) stop("Integer categories required.");
    const R_xlen_t size = Rf_xlength(x);
    if (!size || size > INT_MAX) return R_NilValue;
    const int* values = TYPEOF(x) == LGLSXP ? LOGICAL_RO(x) : INTEGER_RO(x);
    // Scattered missing values make a branch per element unpredictable. NA is
    // the smallest integer, so it never raises the maximum. Shifted by one as
    // an unsigned number it becomes the largest, so it never lowers the minimum.
    constexpr int lanes = 4;
    constexpr unsigned int offset = 0x7fffffffu;
    unsigned int low[lanes], high[lanes];
    int top[lanes];
    std::fill(low, low + lanes, UINT_MAX);
    std::fill(high, high + lanes, 0u);
    std::fill(top, top + lanes, INT_MIN);
    auto update = [&](int lane, int value) {
        const unsigned int shifted = static_cast<unsigned int>(value) + offset;
        low[lane] = std::min(low[lane], shifted);
        high[lane] = std::max(high[lane], shifted);
        top[lane] = std::max(top[lane], value);
    };
    R_xlen_t i = 0;
    for (; i + lanes <= size; i += lanes) {
        update(0, values[i]);
        update(1, values[i + 1]);
        update(2, values[i + 2]);
        update(3, values[i + 3]);
    }
    for (; i < size; ++i) update(0, values[i]);
    const bool missing = *std::max_element(high, high + lanes) == UINT_MAX;
    int maximum = *std::max_element(top, top + lanes);
    int minimum = 0;
    if (maximum == INT_MIN) {
        maximum = -1;
    } else {
        // Undo the shift without leaving the range of int.
        const unsigned int smallest = *std::min_element(low, low + lanes);
        minimum = static_cast<int>(static_cast<int64_t>(smallest) - offset);
    }
    const int64_t span = static_cast<int64_t>(maximum) - minimum + 1;
    if (span + missing > size) return R_NilValue;
    return writable::integers({minimum, static_cast<int>(span), static_cast<int>(missing)});
}

// A bounded count table avoids materializing a group identifier and a
// multiplicity for every input row when a pair of integer keys is unsorted.
static SEXP unordered_pair_counts(list keys)
{
    sexp a = tab_integer_range(VECTOR_ELT(keys, 0));
    sexp b = tab_integer_range(VECTOR_ELT(keys, 1));
    if (a == R_NilValue || b == R_NilValue) return R_NilValue;
    const int* left = INTEGER_RO(a);
    const int* right = INTEGER_RO(b);
    if (left[2] || right[2]) return R_NilValue;
    const R_xlen_t n = Rf_xlength(VECTOR_ELT(keys, 0));
    const int64_t cells = static_cast<int64_t>(left[1]) * right[1];
    if (cells > 2 * static_cast<int64_t>(n) || cells > 4194304) return R_NilValue;

    const int* x = INTEGER_RO(VECTOR_ELT(keys, 0));
    const int* y = INTEGER_RO(VECTOR_ELT(keys, 1));
    std::vector<int> frequency(static_cast<size_t>(cells));
    for (R_xlen_t i = 0; i < n; ++i) {
        if (i % 65536 == 0) check_user_interrupt();
        const int cell = (x[i] - left[0]) * right[1] + (y[i] - right[0]);
        ++frequency[cell];
    }
    std::vector<int> counts;
    for (int size : frequency) {
        if (size == 0) continue;
        if (size > 65536) return R_NilValue;
        if (counts.size() < static_cast<size_t>(size)) counts.resize(size);
        ++counts[size - 1];
    }
    return writable::integers(counts.begin(), counts.end());
}

// Count adjacent key runs only while the input is lexicographically sorted.
// Unsupported or missing keys defer to the ordinary identity-based report.
[[cpp11::register]] SEXP sorted_copy_counts(list keys)
{
    if (!keys.size()) return R_NilValue;
    const R_xlen_t size = Rf_xlength(VECTOR_ELT(keys, 0));
    if (!size || size > INT_MAX) return R_NilValue;
    std::vector<const int*> columns;
    for (R_xlen_t j = 0; j < keys.size(); ++j) {
        SEXP x = VECTOR_ELT(keys, j);
        if (TYPEOF(x) != INTSXP || Rf_xlength(x) != size) return R_NilValue;
        columns.push_back(INTEGER_RO(x));
    }
    std::vector<int> counts;
    int length = 0;
    for (R_xlen_t i = 0; i < size; ++i) {
        if (i % 65536 == 0) check_user_interrupt();
        bool same = i > 0;
        for (const int* x : columns) {
            if (x[i] == NA_INTEGER) return R_NilValue;
            if (same && x[i] < x[i - 1]) {
                if (columns.size() == 2) return unordered_pair_counts(keys);
                return R_NilValue;
            }
            if (same && x[i] != x[i - 1]) same = false;
        }
        if (!same && length) {
            if (length > 65536) return R_NilValue;
            if (counts.size() < static_cast<size_t>(length)) counts.resize(length);
            ++counts[length - 1];
            length = 0;
        }
        ++length;
    }
    if (length > 65536) return R_NilValue;
    if (counts.size() < static_cast<size_t>(length)) counts.resize(length);
    ++counts[length - 1];
    return writable::integers(counts.begin(), counts.end());
}

// The first variable occupies the highest bit so descending codes give
// the documented tie order. Only occupied bins are materialized in R.
[[cpp11::register]] writable::integers observed_histogram(list columns)
{
    if (!columns.size() || columns.size() > 12) stop("Expected one to twelve items.");
    const R_xlen_t size = Rf_xlength(VECTOR_ELT(columns, 0));
    if (size > INT_MAX) stop("Too many observations.");
    std::vector<numeric_view> items;
    for (R_xlen_t j = 0; j < columns.size(); ++j) {
        SEXP x = VECTOR_ELT(columns, j);
        if (Rf_xlength(x) != size) stop("Inconsistent item lengths.");
        items.emplace_back(x);
    }
    writable::integers counts(1 << columns.size());
    int* hist = INTEGER(counts);
    std::fill(hist, hist + counts.size(), 0);
    for (R_xlen_t i = 0; i < size; ++i) {
        if (i % 65536 == 0) check_user_interrupt();
        int code = 0;
        for (const auto& x : items) code = 2 * code + !std::isnan(x[i]);
        ++hist[code];
    }
    return counts;
}

// Count against the original missingness masks. Integer key order matches
// group_locations(), with the missing key in the last occupied slot.
[[cpp11::register]] SEXP missing_integer_groups(integers key, list masks, bool direct)
{
    sexp range = tab_integer_range(key);
    if (range == R_NilValue) return R_NilValue;
    const int* bounds = INTEGER_RO(range);
    const int span = bounds[1] + bounds[2];
    if (span > 65536) return R_NilValue;
    const int* values = INTEGER_RO(key);
    auto slot = [&](R_xlen_t i) {
        return values[i] == NA_INTEGER ? bounds[1] : values[i] - bounds[0];
    };
    std::vector<int> sizes(span), index(span);
    for (R_xlen_t i = 0; i < key.size(); ++i) ++sizes[slot(i)];
    const int groups = span - std::count(sizes.begin(), sizes.end(), 0);
    writable::integers keys(groups), totals(groups);
    int g = 0;
    for (int j = 0; j < span; ++j) {
        if (!sizes[j]) continue;
        index[j] = g;
        keys[g] = j == bounds[1] ? NA_INTEGER : bounds[0] + j;
        totals[g++] = sizes[j];
    }
    const R_xlen_t width = masks.size();
    writable::integers counts(width * groups);
    int* out = INTEGER(counts);
    std::fill(out, out + counts.size(), 0);
    for (R_xlen_t j = 0; j < width; ++j) {
        check_user_interrupt();
        SEXP x = VECTOR_ELT(masks, j);
        if (direct) {
            if (Rf_xlength(x) != key.size()) stop("Inconsistent item lengths.");
            if (TYPEOF(x) == INTSXP) {
                const int* column = INTEGER_RO(x);
                for (R_xlen_t i = 0; i < key.size(); ++i) {
                    out[index[slot(i)] * width + j] += column[i] == NA_INTEGER;
                }
                continue;
            }
            const numeric_view column(x);
            for (R_xlen_t i = 0; i < key.size(); ++i) {
                out[index[slot(i)] * width + j] += std::isnan(column[i]);
            }
            continue;
        }
        if (TYPEOF(x) != LGLSXP || Rf_xlength(x) != key.size() || Rf_isObject(x)) return R_NilValue;
        const int* missing = LOGICAL_RO(x);
        for (R_xlen_t i = 0; i < key.size(); ++i) {
            if (!missing[i]) continue;
            if (missing[i] == NA_LOGICAL) return R_NilValue;
            ++out[index[slot(i)] * width + j];
        }
    }
    return writable::list({keys, totals, counts});
}

// Match the ordinary raw-weight ratio in group_weighted_summary_dbl().
// Exceptional arithmetic must take its rescaled path, including cancellation.
[[cpp11::register]] SEXP weighted_integer_means(integers key, list columns, doubles weights)
{
    sexp range = tab_integer_range(key);
    if (range == R_NilValue) return R_NilValue;
    const int* bounds = INTEGER_RO(range);
    const int span = bounds[1] + bounds[2];
    if (span > 65536 || key.size() != weights.size()) return R_NilValue;
    const int* keys = INTEGER_RO(key);
    const double* w = REAL_RO(weights);
    const R_xlen_t width = columns.size();
    if (!width) return R_NilValue;

    // Accumulate directly at the key offset. Only the final output needs
    // dense group numbers. Retain the original within-group addition order.
    struct totals {
        long double numerator = 0;
        long double mass = 0;
    };
    std::vector<totals> sums(span);
    std::vector<int> first;
    std::vector<unsigned char> seen(span);
    auto slot = [&](R_xlen_t i) {
        return keys[i] == NA_INTEGER ? bounds[1] : keys[i] - bounds[0];
    };
    writable::doubles means;
    bool check_range = false;
    for (R_xlen_t j = 0; j < width; ++j) {
        check_user_interrupt();
        SEXP column = VECTOR_ELT(columns, j);
        if (Rf_xlength(column) != key.size()) return R_NilValue;
        const numeric_view x(column);
        for (R_xlen_t i = 0; i < key.size(); ++i) {
            const int k = slot(i);
            if (!j) {
                // Even the smallest/largest ratio in this interval is normal.
                // Only extreme weights need a full min/max check.
                if (!(w[i] >= 1e-150 && w[i] <= 1e150)) check_range = true;
                if (!seen[k]) {
                    seen[k] = 1;
                    first.push_back(keys[i]);
                }
            }
            const double value = x[i];
            if (std::isnan(value)) continue;
            const double product = value * w[i];
            sums[k].numerator += product;
            sums[k].mass += w[i];
        }
        if (!j) {
            if (check_range) {
                double smallest = R_PosInf, largest = 0;
                for (R_xlen_t i = 0; i < key.size(); ++i) {
                    if (!std::isfinite(w[i]) || w[i] < 0) return R_NilValue;
                    if (w[i] > 0) smallest = std::min(smallest, w[i]);
                    largest = std::max(largest, w[i]);
                }
                if (largest > 0 && smallest / largest < DBL_MIN) return R_NilValue;
            }
            means = writable::doubles(width * first.size());
        }
        for (size_t g = 0; g < first.size(); ++g) {
            totals& group = sums[first[g] == NA_INTEGER ? bounds[1] : first[g] - bounds[0]];
            const double sum = summary_sum(group.numerator);
            const double total = summary_sum(group.mass);
            if (!std::isfinite(sum) || !std::isfinite(total) || (total && !sum)) return R_NilValue;
            means[g * width + j] = total ? sum / total : NA_REAL;
            group = totals{};
        }
    }
    writable::integers labels(first.begin(), first.end());
    return writable::list({labels, R_NilValue, means, R_NilValue});
}

// Keep first-seen key order and input order within groups. The caller handles
// final sorting. Sparse keys and wide group ranges use the general path.
static SEXP compact_summary(integers key, list columns, bool need_n, bool need_sd, bool full)
{
    sexp range = tab_integer_range(key);
    if (range == R_NilValue) return R_NilValue;
    const int* bounds = INTEGER_RO(range);
    const int64_t span = static_cast<int64_t>(bounds[1]) + bounds[2];
    if (span > 65536) return R_NilValue;
    const int* keys = INTEGER_RO(key);
    std::vector<int> lookup(span, -1), first, sizes;
    for (R_xlen_t i = 0; i < key.size(); ++i) {
        if (i % 65536 == 0) check_user_interrupt();
        const int slot = keys[i] == NA_INTEGER ? bounds[1] : keys[i] - bounds[0];
        int& id = lookup[slot];
        if (id < 0) {
            id = static_cast<int>(first.size());
            first.push_back(keys[i]);
            sizes.push_back(0);
        }
        ++sizes[id];
    }
    const R_xlen_t groups = first.size();
    // For a single mean, two sequential scans can apply the same correction
    // as summary_mean without gathering rows into separate group buffers.
    if (!full && !need_n && !need_sd && columns.size() == 1 && groups <= 1024) {
        SEXP column = VECTOR_ELT(columns, 0);
        if (Rf_xlength(column) != key.size()) stop("Column length must match group keys.");
        const numeric_view values(column);
        std::vector<long double> center(groups), residual(groups);
        std::vector<int> observed(groups);
        auto group = [&](R_xlen_t i) {
            return lookup[keys[i] == NA_INTEGER ? bounds[1] : keys[i] - bounds[0]];
        };
        for (R_xlen_t i = 0; i < key.size(); ++i) {
            const double x = values[i];
            if (std::isnan(x)) continue;
            const int g = group(i);
            center[g] += x;
            ++observed[g];
        }
        bool finite = true;
        for (R_xlen_t g = 0; g < groups; ++g) {
            if (!std::isfinite(static_cast<double>(center[g]))) finite = false;
            if (observed[g]) center[g] /= observed[g];
        }
        // Let the general kernel recompute overflowing totals.
        if (finite) {
            check_user_interrupt();
            for (R_xlen_t i = 0; i < key.size(); ++i) {
                const double x = values[i];
                if (std::isnan(x)) continue;
                const int g = group(i);
                residual[g] += x - center[g];
            }
            writable::doubles means(groups);
            for (R_xlen_t g = 0; g < groups; ++g) {
                means[g] = observed[g] ? static_cast<double>(center[g] + residual[g] / observed[g]) : NA_REAL;
            }
            writable::integers labels(first.begin(), first.end());
            const R_xlen_t empty = 0;
            return writable::list({labels, writable::integers(empty), means, writable::doubles(empty)});
        }
    }
    // Stable counting sort keeps each group's input order. Reuse the row
    // positions for every column, filtering only while gathering values.
    std::vector<int> positions(key.size()), ends(groups);
    int offset = 0;
    for (R_xlen_t g = 0; g < groups; ++g) {
        ends[g] = offset;
        offset += sizes[g];
    }
    for (R_xlen_t i = 0; i < key.size(); ++i) {
        const int slot = keys[i] == NA_INTEGER ? bounds[1] : keys[i] - bounds[0];
        positions[ends[lookup[slot]]++] = static_cast<int>(i);
    }
    const R_xlen_t width = columns.size();
    const R_xlen_t rows = groups * width;
    writable::list out(full ? 7 : 4);
    out[0] = writable::integers(first.begin(), first.end());
    writable::integers distinct(full ? rows : 0);
    writable::doubles minima(full ? rows : 0), maxima(full ? rows : 0);
    std::vector<double> slots;
    writable::integers counts(need_n ? rows : 0);
    writable::doubles means(rows), spreads(need_sd ? rows : 0);
    std::vector<double> x;
    const int largest = *std::max_element(sizes.begin(), sizes.end());
    if (full && largest > 524288) return R_NilValue;
    const int threads = largest <= 65536 && groups >= 6 ? stata_threads(key.size()) : 1;
    if (threads == 1 || !parallel_summary(threads, columns, positions, ends, largest,
                                          need_n, need_sd, full, counts, means, spreads,
                                          distinct, minima, maxima)) {
        x.reserve(largest);
        for (R_xlen_t j = 0; j < width; ++j) {
            SEXP column = VECTOR_ELT(columns, j);
            if (Rf_xlength(column) != key.size()) stop("Column length must match group keys.");
            const numeric_view values(column);
            int low = 0;
            std::vector<int> seen;
            if (full && TYPEOF(column) != REALSXP) {
                sexp range = tab_integer_range(column);
                if (range != R_NilValue && INTEGER_RO(range)[1] <= 65536) {
                    low = INTEGER_RO(range)[0];
                    seen.assign(INTEGER_RO(range)[1], -1);
                }
            }
            int start = 0;
            for (R_xlen_t g = 0; g < groups; ++g) {
                if (g % 256 == 0) check_user_interrupt();
                // As in parallel_summary, compact in place without push_back.
                x.resize(sizes[g]);
                size_t observed = 0;
                for (int i = start; i < ends[g]; ++i) {
                    const double value = values[positions[i]];
                    x[observed] = value;
                    observed += !std::isnan(value);
                }
                x.resize(observed);
                start = ends[g];
                const R_xlen_t row = g * width + j;
                if (full) {
                    int count = 0;
                    double lo = R_PosInf, hi = R_NegInf;
                    for (double value : x) {
                        if (!seen.empty()) {
                            int& mark = seen[static_cast<int>(value) - low];
                            if (mark != g) ++count;
                            mark = static_cast<int>(g);
                        }
                        if (value < lo) lo = value;
                        if (value > hi) hi = value;
                    }
                    distinct[row] = seen.empty() ? summary_distinct(x, slots) : count;
                    minima[row] = x.empty() ? NA_REAL : lo;
                    maxima[row] = x.empty() ? NA_REAL : hi;
                }
                if (need_n) counts[row] = static_cast<int>(x.size());
                bool reusable = false;
                const double center = x.empty() ? NA_REAL : summary_mean(x, reusable);
                means[row] = center;
                if (need_sd) {
                    spreads[row] = reusable ? summary_sd_from_center(x, center) : summary_sd(x);
                }
            }
        }
    }
    out[1] = counts;
    out[2] = means;
    out[3] = spreads;
    if (full) {
        out[4] = distinct;
        out[5] = minima;
        out[6] = maxima;
    }
    return out;
}

[[cpp11::register]] SEXP summary_integer_groups(integers key, list columns,
                                              bool need_n, bool need_sd)
{
    return compact_summary(key, columns, need_n, need_sd, false);
}

[[cpp11::register]] SEXP summary_integer_default(integers key, list columns)
{
    return compact_summary(key, columns, true, true, true);
}

// One bit per checked column. Retain one representative row per pattern
// so the R layer can restore indicators and the established tie ordering.
[[cpp11::register]] SEXP missing_pattern_counts(list masks, integers loc)
{
    const R_xlen_t width = masks.size();
    if (!width || width > 32 || loc.size() > INT_MAX) return R_NilValue;
    const R_xlen_t size = Rf_xlength(VECTOR_ELT(masks, 0));
    const int* columns[32];
    for (R_xlen_t j = 0; j < width; ++j) {
        SEXP x = VECTOR_ELT(masks, j);
        if (TYPEOF(x) != LGLSXP || Rf_xlength(x) != size || Rf_isObject(x)) return R_NilValue;
        columns[j] = LOGICAL_RO(x);
    }
    const int* rows = summary_rows(loc, size);
    std::vector<int> first, counts;
    // Limit the dense table to 16 KiB and bound the sparse dictionary too.
    std::vector<int> dense(width <= 12 ? 1u << width : 0, 0);
    std::unordered_map<uint32_t, int> sparse;
    for (R_xlen_t i = 0; i < loc.size(); ++i) {
        if (i % 65536 == 0) check_user_interrupt();
        const int row = rows[i] - 1;
        uint32_t bits = 0;
        for (R_xlen_t j = 0; j < width; ++j) {
            const int value = columns[j][row];
            if (value == NA_LOGICAL) return R_NilValue;
            bits = (bits << 1) | static_cast<uint32_t>(value);
        }
        int& slot = dense.empty() ? sparse[bits] : dense[bits];
        if (!slot) {
            if (first.size() >= 65536) return R_NilValue;
            first.push_back(rows[i]);
            counts.push_back(0);
            slot = static_cast<int>(first.size());
        }
        ++counts[slot - 1];
    }
    writable::list out(2);
    out[0] = writable::integers(first.begin(), first.end());
    out[1] = writable::integers(counts.begin(), counts.end());
    return out;
}

// Bounded character dictionaries avoid an input-sized vctrs hash/sort arena.
// Normalize distinct CHARSXPs once; retain raw first rows for R's key sorting.
[[cpp11::register]] SEXP tab_character_id(strings x, int maximum)
{
    if (maximum < 1) return R_NilValue;
    maximum = std::min(maximum, 4096);
    writable::integers ids(x.size());
    std::unordered_map<SEXP, int> pointers;
    std::unordered_map<std::string, int> identities;
    std::vector<sexp> protected_strings;
    std::vector<int> first;
    // For materialized, low-cardinality strings, avoid an R accessor and
    // a dictionary probe for every row. Pointer collisions use the dictionary.
    const SEXP* values = static_cast<const SEXP*>(DATAPTR_OR_NULL(x));
    SEXP recent[256] = {};
    int codes[256] = {};
    int* output = INTEGER(ids);
    int missing = 0;
    for (R_xlen_t i = 0; i < x.size(); ++i) {
        if (i % 65536 == 0) check_user_interrupt();
        SEXP value = values ? values[i] : STRING_ELT(x, i);
        const size_t slot = (reinterpret_cast<uintptr_t>(value) >> 4) & 255;
        if (recent[slot] == value) {
            output[i] = codes[slot];
            continue;
        }
        auto cached = pointers.find(value);
        if (cached != pointers.end()) { output[i] = cached->second; continue; }
        // ALTREP character vectors need not retain a materialized CHARSXP.
        protected_strings.emplace_back(value);
        int id = 0;
        if (value == NA_STRING) id = missing;
        else {
            if (Rf_getCharCE(value) == CE_BYTES) return R_NilValue;
            const std::string key = safe[Rf_translateCharUTF8](value);
            auto found = identities.find(key);
            if (found != identities.end()) id = found->second;
            else {
                if (first.size() >= static_cast<size_t>(maximum)) return R_NilValue;
                id = static_cast<int>(first.size()) + 1;
                first.push_back(static_cast<int>(i + 1));
                identities.emplace(key, id);
            }
        }
        if (value == NA_STRING && !id) {
            if (first.size() >= static_cast<size_t>(maximum)) return R_NilValue;
            id = static_cast<int>(first.size()) + 1;
            first.push_back(static_cast<int>(i + 1));
            missing = id;
        }
        pointers.emplace(value, id);
        recent[slot] = value;
        codes[slot] = id;
        output[i] = id;
    }
    writable::integers locations(first.size());
    std::copy(first.begin(), first.end(), INTEGER(locations));
    writable::list out(2);
    out[0] = ids;
    out[1] = locations;
    return out;
}

// Encode a low-cardinality string and integer pair in first-seen order.
// The small dictionary uses the same encoding rules as tabulation.
[[cpp11::register]] SEXP summary_pair_keys(strings text, integers number)
{
    if (number.size() != text.size()) stop("Group keys must have equal lengths.");
    sexp range = tab_integer_range(number);
    if (range == R_NilValue) return R_NilValue;
    const int* bounds = INTEGER_RO(range);
    const int width = bounds[1] + bounds[2];
    if (width > 1024) return R_NilValue;
    sexp dictionary = tab_character_id(text, 1024 / width);
    if (dictionary == R_NilValue) return R_NilValue;
    const int* strings_id = INTEGER_RO(VECTOR_ELT(dictionary, 0));
    const int* values = INTEGER_RO(number);
    writable::integers key(number.size());
    int* ids = INTEGER(key);
    std::vector<int> lookup(1024), first;
    for (R_xlen_t i = 0; i < number.size(); ++i) {
        const int slot = values[i] == NA_INTEGER ? bounds[1] : values[i] - bounds[0];
        int& id = lookup[(strings_id[i] - 1) * width + slot];
        if (!id) {
            first.push_back(i + 1);
            id = static_cast<int>(first.size());
        }
        ids[i] = id;
    }
    writable::integers locations(first.begin(), first.end());
    return writable::list({key, locations});
}

// Both dimensions have dense integer identities. A character dimension supplies
// appearance codes plus R/vctrs's order of its compact dictionary. Other integer
// dimensions use their raw values and range, including a final missing cell.
// Unweighted counts of dense integer cells. The count and first row share one
// record, so each input row touches a single table entry.
static SEXP dense_cell_counts(
    const int* values, const int* others, R_xlen_t size, const integers& range,
    const integers& other_range, size_t cells, bool integer_first)
{
    struct cell { int count = 0; int first = 0; };
    std::vector<cell> table(cells);
    const int64_t low = range[0], missing = range[1];
    const uint64_t dimension = static_cast<uint64_t>(range[1]) + range[2];
    const int64_t other_low = others ? static_cast<int64_t>(other_range[0]) : 0;
    const int64_t other_missing = others ? static_cast<int64_t>(other_range[1]) : 0;
    const uint64_t other_dimension = others ?
        static_cast<uint64_t>(other_range[1]) + other_range[2] : 1;
    const uint64_t step = integer_first ? other_dimension : 1;
    const uint64_t other_step = integer_first ? 1 : dimension;
    R_xlen_t observed = 0;
    for (R_xlen_t start = 0; start < size; start += 65536) {
        check_user_interrupt();
        const R_xlen_t end = std::min<R_xlen_t>(size, start + 65536);
        for (R_xlen_t i = start; i < end; ++i) {
            // Identities below the range wrap to large values and fail the check.
            const uint64_t id = static_cast<uint64_t>(
                values[i] == NA_INTEGER ? missing : values[i] - low);
            const uint64_t other_id = !others ? 0 : static_cast<uint64_t>(
                others[i] == NA_INTEGER ? other_missing : others[i] - other_low);
            if (id >= dimension || other_id >= other_dimension) stop("Invalid category identity.");
            cell& entry = table[id * step + other_id * other_step];
            if (entry.count++ == 0) { entry.first = static_cast<int>(i + 1); ++observed; }
        }
    }
    writable::integers locations(observed), counts(observed);
    R_xlen_t k = 0;
    for (const cell& entry : table) {
        if (!entry.count) continue;
        locations[k] = entry.first;
        counts[k++] = entry.count;
    }
    return writable::list({locations, counts});
}

[[cpp11::register]] SEXP tab_count_dense(
    SEXP x, integers range, SEXP other, integers other_range, integers order,
    SEXP weights, bool integer_first)
{
    if (TYPEOF(x) != INTSXP && TYPEOF(x) != LGLSXP) stop("Integer categories required.");
    const bool one_way = other == R_NilValue;
    if (!one_way && TYPEOF(other) != INTSXP && TYPEOF(other) != LGLSXP) stop("Integer categories required.");
    const R_xlen_t size = Rf_xlength(x);
    if (!one_way && Rf_xlength(other) != size) stop("Category identities must have equal lengths.");
    if (range.size() != 3 || range[1] < 0 || range[2] < 0 || range[2] > 1 ||
        (other_range.size() && (other_range.size() != 3 || other_range[1] < 0 ||
                               other_range[2] < 0 || other_range[2] > 1))) {
        stop("Invalid integer category range.");
    }
    if (weights != R_NilValue && (TYPEOF(weights) != REALSXP || Rf_xlength(weights) != size)) {
        stop("Weights must match category identities.");
    }
    const uint64_t dimension = static_cast<uint64_t>(range[1]) + range[2];
    const uint64_t other_dimension = one_way ? 1 : other_range.size() ?
        static_cast<uint64_t>(other_range[1]) + other_range[2] : order.size();
    const uint64_t grid = dimension * other_dimension;
    if (size > INT_MAX || grid > static_cast<uint64_t>(size)) return R_NilValue;
    for (int rank : order) {
        if (rank == NA_INTEGER || rank < 0 || static_cast<uint64_t>(rank) >= other_dimension) {
            stop("Invalid category order.");
        }
    }
    const size_t cells = static_cast<size_t>(grid);
    const int* values = TYPEOF(x) == LGLSXP ? LOGICAL_RO(x) : INTEGER_RO(x);
    const int* others = one_way ? nullptr :
        TYPEOF(other) == LGLSXP ? LOGICAL_RO(other) : INTEGER_RO(other);
    const double* w = weights == R_NilValue ? nullptr : REAL_RO(weights);
    if (!w && (one_way || other_range.size())) {
        return dense_cell_counts(values, others, size, range, other_range, cells, integer_first);
    }
    std::vector<int> first(cells, 0), counts(w ? 0 : cells, 0);
    std::vector<long double> sums(w ? cells : 0, 0);
    R_xlen_t observed = 0;
    for (R_xlen_t i = 0; i < size; ++i) {
        if (i % 65536 == 0) check_user_interrupt();
        const int value = values[i], other_value = one_way ? 0 : others[i];
        const int64_t id = value == NA_INTEGER ? range[1] : static_cast<int64_t>(value) - range[0];
        int64_t other_id;
        if (one_way) {
            other_id = 0;
        } else if (other_range.size()) {
            other_id = other_value == NA_INTEGER ? other_range[1] :
                static_cast<int64_t>(other_value) - other_range[0];
        } else {
            if (other_value < 1 || static_cast<uint64_t>(other_value) > other_dimension) {
                stop("Invalid category identity.");
            }
            other_id = order[other_value - 1];
        }
        if (id < 0 || static_cast<uint64_t>(id) >= dimension || other_id < 0 ||
            static_cast<uint64_t>(other_id) >= other_dimension) stop("Invalid category identity.");
        const size_t cell = integer_first ? static_cast<size_t>(id) * other_dimension + other_id :
            static_cast<size_t>(other_id) * dimension + id;
        if (first[cell] == 0) { first[cell] = static_cast<int>(i + 1); ++observed; }
        if (w) sums[cell] += w[i];
        else ++counts[cell];
    }
    writable::integers locations(observed);
    writable::list out(2);
    out[1] = w ? static_cast<SEXP>(writable::doubles(observed)) :
        static_cast<SEXP>(writable::integers(observed));
    R_xlen_t k = 0;
    for (size_t cell = 0; cell < cells; ++cell) {
        if (!first[cell]) continue;
        locations[k] = first[cell];
        if (w) REAL(VECTOR_ELT(out, 1))[k] = summary_sum(sums[cell]);
        else INTEGER(VECTOR_ELT(out, 1))[k] = counts[cell];
        ++k;
    }
    out[0] = locations;
    return out;
}

// Sums and cumulative sums over the 1-based row locations of each group.
// Both accumulate in long double in location order, as base sum() and
// cumsum() do, without allocating one subset per group. As in base R,
// arithmetic mixing NA and NaN does not guarantee which missing payload wins.

SEXP group_locations(const list& locs, R_xlen_t g)
{
    SEXP loc = VECTOR_ELT(locs, g);
    if (TYPEOF(loc) != INTSXP) stop("Group locations must be integer vectors.");
    return loc;
}

[[cpp11::register]] writable::doubles group_sum_dbl(doubles x, list locs)
{
    const double* values = REAL_RO(x);
    R_xlen_t groups = locs.size();
    writable::doubles out(groups);
    double* result = REAL(out);
    for (R_xlen_t g = 0; g < groups; ++g) {
        SEXP loc = group_locations(locs, g);
        const int* rows = INTEGER_RO(loc);
        R_xlen_t size = Rf_xlength(loc);
        long double total = 0.0L;
        for (R_xlen_t k = 0; k < size; ++k) {
            total += values[rows[k] - 1];
        }
        result[g] = total > DBL_MAX ? R_PosInf :
            total < -DBL_MAX ? R_NegInf : static_cast<double>(total);
    }
    return out;
}

// As mean() on doubles: a long double mean, recomputed from smaller terms
// if the total overflows, then refined by the mean residual.
[[cpp11::register]] writable::doubles group_mean_dbl(doubles x, list locs)
{
    const double* values = REAL_RO(x);
    R_xlen_t groups = locs.size();
    writable::doubles out(groups);
    double* result = REAL(out);
    for (R_xlen_t g = 0; g < groups; ++g) {
        SEXP loc = group_locations(locs, g);
        const int* rows = INTEGER_RO(loc);
        R_xlen_t size = Rf_xlength(loc);
        long double total = 0.0L;
        for (R_xlen_t k = 0; k < size; ++k) {
            total += values[rows[k] - 1];
        }
        if (R_FINITE(static_cast<double>(total))) {
            total /= size;
        } else {
            long double scaled = 0.0L;
            for (R_xlen_t k = 0; k < size; ++k) {
                scaled += values[rows[k] - 1] / size;
            }
            total = scaled;
        }
        if (R_FINITE(static_cast<double>(total))) {
            long double residual = 0.0L;
            for (R_xlen_t k = 0; k < size; ++k) {
                residual += values[rows[k] - 1] - total;
            }
            total += residual / size;
        }
        result[g] = static_cast<double>(total);
    }
    return out;
}

[[cpp11::register]] writable::doubles group_cumsum_dbl(doubles x, list locs)
{
    const double* values = REAL_RO(x);
    R_xlen_t n = x.size();
    writable::doubles out(n);
    double* result = REAL(out);
    std::fill(result, result + n, NA_REAL);
    for (R_xlen_t g = 0; g < locs.size(); ++g) {
        SEXP loc = group_locations(locs, g);
        const int* rows = INTEGER_RO(loc);
        R_xlen_t size = Rf_xlength(loc);
        // As cumsum(): once an NA appears, the rest is NA; a NaN input gives
        // R's NaN until any later NA. Other values accumulate.
        long double total = 0.0L;
        bool na = false;
        bool nan = false;
        for (R_xlen_t k = 0; k < size; ++k) {
            double value = values[rows[k] - 1];
            double& cumulative = result[rows[k] - 1];
            if (na || R_IsNA(value)) {
                na = true;
                cumulative = NA_REAL;
            } else if (nan || std::isnan(value)) {
                nan = true;
                cumulative = R_NaN;
            } else {
                total += value;
                cumulative = static_cast<double>(total);
            }
        }
    }
    return out;
}

// The kernels below take values already arranged in contiguous segments, one
// per group, with `sizes` giving each segment's length.

const int* segment_sizes(const doubles& values, const integers& sizes)
{
    const int* n = INTEGER_RO(sizes);
    R_xlen_t total = 0;
    for (R_xlen_t g = 0; g < sizes.size(); ++g) {
        if (n[g] == NA_INTEGER || n[g] < 0) stop("Group sizes must be nonnegative.");
        total += n[g];
    }
    if (total != values.size()) stop("Group sizes must add up to the number of values.");
    return n;
}

// As min() or max() of each segment: R's rmin()/rmax() scan, where any NA
// trumps NaN, then the combination with the +Inf or -Inf starting value.
// Empty segments give NA, as summ() reports them.
writable::doubles group_extreme(doubles values, integers sizes, bool maximum)
{
    const double* x = REAL_RO(values);
    const int* n = segment_sizes(values, sizes);
    writable::doubles out(sizes.size());
    double* result = REAL(out);
    R_xlen_t start = 0;
    for (R_xlen_t g = 0; g < sizes.size(); ++g) {
        double s = 0.0;
        bool updated = false;
        for (R_xlen_t k = start; k < start + n[g]; ++k) {
            if (ISNAN(x[k])) {
                if (!ISNA(s)) s = x[k];
                updated = true;
            } else if (!updated || (maximum ? x[k] > s : x[k] < s)) {
                s = x[k];
                updated = true;
            }
        }
        double cumulative = maximum ? R_NegInf : R_PosInf;
        if (!updated) {
            cumulative = NA_REAL;
        } else if (ISNAN(s)) {
            if (ISNA(s)) cumulative = s;
            else cumulative += s;
        } else if (maximum ? s > cumulative : s < cumulative) {
            cumulative = s;
        }
        result[g] = cumulative;
        start += n[g];
    }
    return out;
}

[[cpp11::register]] writable::doubles group_min_dbl(doubles values, integers sizes)
{
    return group_extreme(values, sizes, false);
}

[[cpp11::register]] writable::doubles group_max_dbl(doubles values, integers sizes)
{
    return group_extreme(values, sizes, true);
}

// As var() of each segment with NAs propagated (R's cov_na_1() in cov.c): a
// two-pass long double mean rounded to double, then long double squared
// deviations divided by n - 1. Segments with fewer than two values, or with
// any NA or NaN, give NA.
[[cpp11::register]] writable::doubles group_var_dbl(doubles values, integers sizes)
{
    const double* x = REAL_RO(values);
    const int* n = segment_sizes(values, sizes);
    writable::doubles out(sizes.size());
    double* result = REAL(out);
    R_xlen_t start = 0;
    for (R_xlen_t g = 0; g < sizes.size(); ++g) {
        const double* xx = x + start;
        R_xlen_t size = n[g];
        start += size;
        bool has_na = false;
        for (R_xlen_t k = 0; k < size; ++k) {
            if (ISNAN(xx[k])) {
                has_na = true;
                break;
            }
        }
        if (size <= 1 || has_na) {
            result[g] = NA_REAL;
            continue;
        }
        long double sum = 0.0L;
        for (R_xlen_t k = 0; k < size; ++k) sum += xx[k];
        long double tmp = sum / size;
        if (R_FINITE(static_cast<double>(tmp))) {
            sum = 0.0L;
            for (R_xlen_t k = 0; k < size; ++k) sum += (xx[k] - tmp);
            tmp = tmp + sum / size;
        }
        long double xxm = static_cast<double>(tmp);
        sum = 0.0L;
        for (R_xlen_t k = 0; k < size; ++k) {
            sum += static_cast<long double>(xx[k] - xxm) * (xx[k] - xxm);
        }
        result[g] = static_cast<double>(sum / (size - 1));
    }
    return out;
}

// Stata's weighted percentiles, as weighted_quantile() in R/weights.R, for
// each segment sorted by value (stable, so ties keep row order). Values with
// zero weight are dropped; cumulative weights round a long double running sum
// as cumsum() does. Column j of the result holds probability j.
[[cpp11::register]] writable::doubles group_weighted_quantile_dbl(
    doubles values, doubles weights, integers sizes, doubles probs)
{
    const double* x = REAL_RO(values);
    const double* w = REAL_RO(weights);
    const int* n = segment_sizes(values, sizes);
    if (weights.size() != values.size()) stop("Weights must match the values.");
    const double* p = REAL_RO(probs);
    R_xlen_t groups = sizes.size();
    R_xlen_t nprob = probs.size();
    writable::doubles out(groups * nprob);
    double* result = REAL(out);
    std::vector<double> kept;
    std::vector<double> cumulative;
    const double epsilon = 1e-7;
    R_xlen_t start = 0;
    for (R_xlen_t g = 0; g < groups; ++g) {
        kept.clear();
        cumulative.clear();
        long double running = 0.0L;
        double maximum = 0.0;
        for (R_xlen_t k = start; k < start + n[g]; ++k) {
            if (!(w[k] > 0)) continue;
            kept.push_back(x[k]);
            maximum = std::max(maximum, w[k]);
            running += w[k];
            cumulative.push_back(static_cast<double>(running));
        }
        // Only overflowing totals need a second pass with scaled weights.
        if (running > DBL_MAX) {
            cumulative.clear();
            running = 0.0L;
            for (R_xlen_t k = start; k < start + n[g]; ++k) {
                if (!(w[k] > 0)) continue;
                running += w[k] / maximum;
                cumulative.push_back(static_cast<double>(running));
            }
        }
        start += n[g];
        R_xlen_t size = kept.size();
        for (R_xlen_t j = 0; j < nprob; ++j) {
            double& q = result[g + j * groups];
            if (size == 0) {
                q = NA_REAL;
                continue;
            }
            if (p[j] <= 0) {
                q = kept[0];
                continue;
            }
            if (p[j] >= 1) {
                q = kept[size - 1];
                continue;
            }
            double total = cumulative[size - 1];
            double target = p[j] * total;
            double tolerance = epsilon * total;
            R_xlen_t exact = -1;
            for (R_xlen_t i = 0; i < size; ++i) {
                if (std::fabs(cumulative[i] - target) <= tolerance) {
                    exact = i;
                    break;
                }
            }
            if (exact >= 0 && exact < size - 1) {
                double a = kept[exact];
                double b = kept[exact + 1];
                double midpoint = (a + b) / 2;
                q = std::isinf(midpoint) && std::isfinite(a) && std::isfinite(b) ?
                    a / 2 + b / 2 : midpoint;
                continue;
            }
            R_xlen_t above = -1;
            for (R_xlen_t i = 0; i < size; ++i) {
                if (cumulative[i] > target) {
                    above = i;
                    break;
                }
            }
            if (above < 0) stop("subscript out of bounds");
            q = kept[above];
        }
    }
    return out;
}
