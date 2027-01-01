/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// REAL_VECTOR, the type of the HANA Cloud vector engine: embeddings as single-precision numbers, kept as the text
/// "[0.1,0.2,0.3]", and measures of similarity search.
module neko.services.database.domain.types.vector;

import std.algorithm : map;
import std.array : array, join, split;
import std.conv : to;
import std.exception : enforce;
import std.format : format;
import std.math : isFinite, sqrt;
import std.string : strip;

@safe:

/// As in HANA Cloud.
enum size_t maxVectorDimensions = 65_000;

float[] parseVector(string text) {
    auto t = text.strip;
    enforce(t.length > 2 && t[0] == '[' && t[$ - 1] == ']', "REAL_VECTOR needs a list like [0.1, 0.2]: " ~ shorten(text));
    float[] result;
    foreach (part; t[1 .. $ - 1].split(",")) {
        float f;
        try
            f = part.strip.to!float;
        catch (Exception)
            throw new Exception("Not a number in REAL_VECTOR: " ~ shorten(part));
        enforce(isFinite(f), "Not a number in REAL_VECTOR: " ~ shorten(part));
        result ~= f;
    }
    enforce(result.length <= maxVectorDimensions, "REAL_VECTOR has at most 65000 dimensions");
    return result;
}

/// One spelling for equal vectors; nine digits restore a float exactly.
string normalizeVector(string text) {
    return "[" ~ parseVector(text).map!(f => format("%.9g", f)).join(",") ~ "]";
}

/// 1: same direction, 0: unrelated, -1: opposite. NaN if one of the vectors has no length.
double cosineSimilarity(const float[] a, const float[] b) {
    checkDimensions(a, b);
    double dot = 0, na = 0, nb = 0;
    foreach (i, x; a) {
        dot += cast(double) x * b[i];
        na += cast(double) x * x;
        nb += cast(double) b[i] * b[i];
    }
    return na == 0 || nb == 0 ? double.nan : dot / (sqrt(na) * sqrt(nb));
}

/// Euclidean distance.
double l2Distance(const float[] a, const float[] b) {
    checkDimensions(a, b);
    double sum = 0;
    foreach (i, x; a) {
        immutable d = cast(double) x - b[i];
        sum += d * d;
    }
    return sqrt(sum);
}

/// Additional measures adapted from uim-databases/vector for REAL_VECTOR.
double manhattanDistance(const float[] a, const float[] b) {
    import std.math : abs;
    checkDimensions(a, b);
    double sum = 0;
    foreach (i, x; a) sum += abs(cast(double)x - b[i]);
    return sum;
}

double dotProduct(const float[] a, const float[] b) {
    checkDimensions(a, b);
    double sum = 0;
    foreach (i, x; a) sum += cast(double)x * b[i];
    return sum;
}

private void checkDimensions(const float[] a, const float[] b) {
    enforce(a.length == b.length, "The vectors have different dimensions: " ~ a.length.to!string ~ " and " ~ b.length.to!string);
}

private string shorten(string s) {
    return s.length > 40 ? s[0 .. 40] ~ "…" : s;
}

unittest {
    import std.exception : assertThrown;
    import std.math : isClose, isNaN;

    assert(normalizeVector(" [ 1, 0.5 ,-2e0] ") == "[1,0.5,-2]");
    assert(normalizeVector(normalizeVector("[0.1,0.333333343]")) == normalizeVector("[0.1,0.333333343]"));
    foreach (bad; ["", "[]", "1,2", "[1,x]", "[nan]", "[1,]", "[1e99]"])
        assertThrown(parseVector(bad), bad);
    assert(isClose(cosineSimilarity([1, 0], [1, 1]), 0.70710678, 1e-6) && cosineSimilarity([2, 0], [1, 0]) == 1);
    assert(isNaN(cosineSimilarity([0, 0], [1, 0])));
    assert(l2Distance([0, 0], [3, 4]) == 5);
    assert(manhattanDistance([1, 3], [3, 0]) == 5);
    assert(dotProduct([1, -2], [3, 4]) == -5);
    assertThrown(dotProduct([1], []));
    assertThrown(manhattanDistance([], [1]));
    assertThrown(l2Distance([1], [1, 2]));
}
