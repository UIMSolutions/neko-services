/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Suel (aka UIManufaktur)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UIManufaktur)
*****************************************************************************************************************/
// Adapted for Neko Database from uim-databases. See docs/uim-databases.md.
module neko.services.database.domain.services.metrics;

import std.algorithm;
import std.array;
import std.math;
import std.exception : enforce;

@safe:

/// Aggregation result
struct MetricSummary {
    string metric;
    string[string] tags;

    // Aggregations
    double sum;
    double mean;
    double min;
    double max;
    double stddev;
    long count;
    double[] percentiles; // p50, p75, p95, p99

}

/// Aggregation engine
class AggregationEngine {
    /// Calculate aggregations
    static MetricSummary aggregate(string metric, string[string] tags, double[] values) {
        MetricSummary result;
        result.metric = metric;
        result.tags = tags.dup;
        foreach (v; values) enforce(isFinite(v), "Expected finite samples");
        result.count = cast(long)values.length;

        if (values.empty) {
            return result;
        }

        // Sum and mean
        result.sum = 0;
        foreach (v; values) {
            result.sum += v;
        }
        result.mean = result.sum / values.length;

        // Min and max
        result.min = values.minElement();
        result.max = values.maxElement();

        // Standard deviation
        double variance = 0;
        foreach (v; values) {
            variance += (v - result.mean) * (v - result.mean);
        }
        variance /= values.length;
        result.stddev = sqrt(variance);

        // Percentiles
        auto sorted = values.dup.sort().array;
        result.percentiles = [
            percentile(sorted, 50),
            percentile(sorted, 75),
            percentile(sorted, 95),
            percentile(sorted, 99)
        ];

        return result;
    }

    /// Calculate rate of change
    static double[] calculateRate(double[] values) {
        double[] rates;
        for (size_t i = 1; i < values.length; i++) {
            rates ~= values[i] - values[i - 1];
        }
        return rates;
    }

    /// Moving average
    static double[] movingAverage(double[] values, size_t window) {
        double[] result;
        enforce(window > 0, "Empty window");
        if (values.empty) return [];
        if (window > values.length) window = values.length;

        for (size_t i = 0; i < values.length - window + 1; i++) {
            double sum = 0;
            for (size_t j = i; j < i + window; j++) {
                sum += values[j];
            }
            result ~= sum / window;
        }
        return result;
    }

    /// Exponential weighted moving average
    static double[] ewma(double[] values, double alpha) {
        double[] result;
        enforce(alpha >= 0 && alpha <= 1, "Invalid weight");
        if (values.empty) return result;

        result ~= values[0];
        for (size_t i = 1; i < values.length; i++) {
            result ~= alpha * values[i] + (1 - alpha) * result[i - 1];
        }
        return result;
    }

    private {
        static double percentile(double[] sorted, int p) {
            if (sorted.empty) return 0;
            size_t idx = (cast(ulong)p * sorted.length) / 100;
            if (idx >= sorted.length) idx = sorted.length - 1;
            return sorted[idx];
        }
    }
}

unittest {
    import std.exception : assertThrown;
    alias M = AggregationEngine;
    double[] samples = [1, 2, 3];
    auto summary = M.aggregate("load", null, samples);
    assert(summary.mean == 2 && summary.percentiles[0] == 2);
    assert(M.movingAverage(samples, 2) == [1.5, 2.5]);
    assert(M.movingAverage(null, 3).length == 0);
    assert(M.ewma(samples, 0.5) == [1.0, 1.5, 2.25]);
    assertThrown(M.movingAverage(samples, 0));
    assertThrown(M.ewma(samples, double.nan));
}
