#include "cpp11.hpp"
#include "cpp11/doubles.hpp"
#include "cpp11/integers.hpp"
#include <algorithm>
#include <climits>
#include <cmath>
#include <cstdint>
#include <utility>
#include <vector>

using namespace cpp11;
namespace writable = cpp11::writable;

// Adjacent rows suffice for consecutive, exactly representable periods.
// Defer fractional times, ambiguous keys and repeated periods to panel_rows.
[[cpp11::register]] SEXP panel_first_difference(doubles x, integers period, integers id)
{
    const R_xlen_t n = x.size();
    if (period.size() != n || id.size() != n) return R_NilValue;
    const int* keys = INTEGER_RO(id);
    const int* t = INTEGER_RO(period);
    const double* values = REAL_RO(x);
    writable::doubles result(n);
    double* change = REAL(result);
    for (R_xlen_t i = 0; i < n; ++i) {
        if (i % 65536 == 0) check_user_interrupt();
        if (keys[i] == NA_INTEGER || (i && keys[i] < keys[i - 1]) ||
            t[i] == NA_INTEGER) {
            return R_NilValue;
        }
        const bool same = i && keys[i] == keys[i - 1];
        if (same && t[i] <= t[i - 1]) return R_NilValue;
        const double previous = same && t[i] - 1 == t[i - 1] ? values[i - 1] : NA_REAL;
        if (std::isnan(values[i]) && R_IsNaN(values[i])) return R_NilValue;
        change[i] = values[i] - previous;
    }
    return result;
}

// For interleaved, densely numbered panels, index actual periods directly.
// Leave missing keys, duplicates and fractional calendar rules to panel_rows.
[[cpp11::register]] SEXP panel_dense_index(doubles period, integers id, double shift)
{
    const R_xlen_t n = period.size();
    if (!n || n > INT_MAX || id.size() != n || !std::isfinite(shift) ||
        std::fabs(shift) > INT_MAX || shift != std::trunc(shift)) return R_NilValue;
    const double* t = REAL_RO(period);
    const int* key = INTEGER_RO(id);
    int low = INT_MAX, high = INT_MIN, first = INT_MAX, last = INT_MIN;
    for (R_xlen_t i = 0; i < n; ++i) {
        if (i % 65536 == 0) check_user_interrupt();
        if (key[i] == NA_INTEGER || !(t[i] >= INT_MIN && t[i] <= INT_MAX) ||
            t[i] != std::trunc(t[i])) return R_NilValue;
        low = std::min(low, key[i]);
        high = std::max(high, key[i]);
        first = std::min(first, static_cast<int>(t[i]));
        last = std::max(last, static_cast<int>(t[i]));
    }
    const int64_t width = static_cast<int64_t>(last) - first + 1;
    const int64_t groups = static_cast<int64_t>(high) - low + 1;
    if (groups > 2LL * n / width) return R_NilValue;
    std::vector<int> index(groups * width, NA_INTEGER);
    auto start = [&](R_xlen_t i) { return (static_cast<int64_t>(key[i]) - low) * width; };
    for (R_xlen_t i = 0; i < n; ++i) {
        if (i % 65536 == 0) check_user_interrupt();
        int& cell = index[start(i) + static_cast<int64_t>(t[i]) - first];
        if (cell != NA_INTEGER) return R_NilValue;
        cell = static_cast<int>(i + 1);
    }
    writable::integers out(n);
    int* rows = INTEGER(out);
    for (R_xlen_t i = 0; i < n; ++i) {
        if (i % 65536 == 0) check_user_interrupt();
        const double target = t[i] - shift;
        rows[i] = target < first || target > last ? NA_INTEGER :
            index[start(i) + static_cast<int64_t>(target) - first];
    }
    return out;
}

// Scan contiguous panels in increasing time order. Return NULL to use the
// general matcher if keys recur, periods repeat, or time needs special handling.
[[cpp11::register]] SEXP panel_sorted_index(doubles period, integers id, double shift)
{
    const R_xlen_t n = period.size();
    if (id.size() != n) stop("Panel identifiers must match periods.");
    if (n > INT_MAX || !R_FINITE(shift)) return R_NilValue;
    const double* t = REAL_RO(period);
    const int* keys = INTEGER_RO(id);
    writable::integers result(n);
    R_xlen_t start = 0;
    while (start < n) {
        if (keys[start] == NA_INTEGER || !R_FINITE(t[start])) return R_NilValue;
        R_xlen_t end = start + 1;
        while (end < n && keys[end] == keys[start]) {
            if (!R_FINITE(t[end]) || t[end] <= t[end - 1]) return R_NilValue;
            ++end;
        }
        if (end < n && keys[end] < keys[start]) return R_NilValue;
        R_xlen_t j = start;
        for (R_xlen_t i = start; i < end; ++i) {
            if (i % 65536 == 0) check_user_interrupt();
            const double target = t[i] - shift;
            while (j < end && t[j] < target) ++j;
            // A shift too small to change the period must not match its own row.
            result[i] = j < end && t[j] == target && (shift == 0 || j != i)
                ? static_cast<int>(j + 1) : NA_INTEGER;
        }
        start = end;
    }
    return result;
}

// For each row, the 1-based row whose period equals period - shift, or NA,
// as match(period - shift, period) gives for distinct periods. Rows are
// visited in ascending period order, so one forward walk finds every target:
// subtracting a constant keeps the targets in order. `order` supplies that
// order for long vectors (R's radix sort is faster there); otherwise unsorted
// periods are sorted here, avoiding order()'s per-call cost in small groups.
// Periods must not be missing. Returns NULL if two periods are equal, so the
// caller can report the repeated time.
[[cpp11::register]] SEXP panel_lag_index(doubles period, SEXP order, double shift)
{
    const double* value = REAL_RO(period);
    R_xlen_t n = period.size();
    std::vector<int> sorted;
    if (order != R_NilValue) {
        if (TYPEOF(order) != INTSXP || Rf_xlength(order) != n) {
            stop("`order` must be an integer permutation of the periods.");
        }
        const int* given = INTEGER_RO(order);
        sorted.assign(given, given + n);
        for (int& row : sorted) --row;
    } else if (!std::is_sorted(value, value + n)) {
        std::vector<std::pair<double, int>> pairs(n);
        for (R_xlen_t i = 0; i < n; ++i) pairs[i] = {value[i], static_cast<int>(i)};
        std::sort(pairs.begin(), pairs.end());
        sorted.resize(n);
        for (R_xlen_t k = 0; k < n; ++k) sorted[k] = pairs[k].second;
    }
    auto row = [&](R_xlen_t k) -> R_xlen_t { return sorted.empty() ? k : sorted[k]; };
    for (R_xlen_t k = 1; k < n; ++k) {
        if (!(value[row(k)] > value[row(k - 1)])) return R_NilValue;
    }
    writable::integers out(n);
    int* result = INTEGER(out);
    R_xlen_t j = 0;
    for (R_xlen_t k = 0; k < n; ++k) {
        double target = value[row(k)] - shift;
        while (j < n && value[row(j)] < target) ++j;
        // An infinite period less a shift is unchanged; it has no earlier row.
        result[row(k)] = j < n && value[row(j)] == target && (shift == 0 || j != k)
            ? static_cast<int>(row(j) + 1) : NA_INTEGER;
    }
    return out;
}
