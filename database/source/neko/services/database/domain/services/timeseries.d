/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Suel (aka UIManufaktur)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UIManufaktur)
*****************************************************************************************************************/
// Adapted for Neko Database from uim-databases. See docs/uim-databases.md.
module neko.services.database.domain.services.timeseries;

import std.algorithm : sort;
import std.datetime;
import std.math : isFinite;
import std.conv : to;

@safe:

/// Aggregation operations
enum Aggregation {
  MIN,
  MAX,
  AVG,
  SUM,
  COUNT
}

/// A single time series data point
struct TimePoint {
  SysTime timestamp;
  double value;
}

/// Aggregation result
struct AggregationResult {
  Aggregation aggregation;
  double value;
  ulong count;
  SysTime from;
  SysTime to;
}

/// Downsampled time bucket
struct DownsamplePoint {
  SysTime timestamp;
  double value;
  ulong count;
}

/// Time series interface
interface ITimeSeries {
  string name() const;
  string[string] tags() const;
  void addPoint(TimePoint point);
  void addPoints(TimePoint[] points);
  TimePoint[] queryRange(SysTime from, SysTime to);
  TimePoint latest();
  size_t count() const;
}

/// Time series database interface
interface ITimeSeriesDatabase {
  ITimeSeries createSeries(string name, string[string] tags);
  ITimeSeries getSeries(string name, string[string] tags);
  bool hasSeries(string name, string[string] tags) const;
  void deleteSeries(string name, string[string] tags);
  string[] listSeries() const;

  void writePoint(string name, string[string] tags, TimePoint point);
  void writePoints(string name, string[string] tags, TimePoint[] points);

  TimePoint[] query(string name, string[string] tags, SysTime from, SysTime to);
  AggregationResult aggregate(string name, string[string] tags, SysTime from, SysTime to, Aggregation aggregation);
  DownsamplePoint[] downsample(string name, string[string] tags, SysTime from, SysTime to, Duration interval, Aggregation aggregation);
}

/// Base exception for time series operations
class TimeSeriesException : Exception {
  this(string message) {
    super(message);
  }
}

/// Thrown when a series is not found
class SeriesNotFoundException : TimeSeriesException {
  this(string name, string[string] tags) {
    super("Series not found: " ~ name);
  }

}

/// Thrown when a series already exists
class DuplicateSeriesException : TimeSeriesException {
  this(string name, string[string] tags) {
    super("Series already exists: " ~ name);
  }
}

/// Thrown when time ranges are invalid
class InvalidTimeRangeException : TimeSeriesException {
  this(string message) {
    super(message);
  }
}

/// Thrown when a point is invalid
class InvalidPointException : TimeSeriesException {
  this(string message) {
    super(message);
  }
}

/// Thrown when aggregation name is invalid
class InvalidAggregationException : TimeSeriesException {
  this(string name) {
    super("Invalid aggregation: " ~ name);
  }
}

/// Thrown for database-level errors
class TimeSeriesDatabaseException : TimeSeriesException {
  this(string message) {
    super(message);
  }
}

/// Time series implementation
class TimeSeries : ITimeSeries {
  private {
    string _name;
    string[string] _tags;
    TimePoint[] _points;
  }

  this(string name, string[string] tags) {
    _name = name;
    _tags = tags.dup;
    _points = [];
  }

  override string name() const {
    return _name;
  }

  override string[string] tags() const {
    string[string] snapshot;
    foreach (key, value; _tags) snapshot[key] = value;
    return snapshot;
  }

  /// Detached copy in timestamp order, including duplicate timestamps.
  TimePoint[] samples() {
    return _points.dup;
  }

  override void addPoint(TimePoint point) {
    if (!isFinite(point.value)) {
      throw new InvalidPointException("Point value must be finite");
    }

    if (_points.length == 0 || _points[$ - 1].timestamp <= point.timestamp) {
      _points ~= point;
      return;
    }

    size_t index = upperBoundIndex(point.timestamp);
    _points = _points[0 .. index] ~ [point] ~ _points[index .. $];
  }

  override void addPoints(TimePoint[] points) {
    foreach (point; points) {
      addPoint(point);
    }
  }

  override TimePoint[] queryRange(SysTime from, SysTime to) {
    if (from > to) {
      throw new InvalidTimeRangeException("from must be <= to");
    }

    if (_points.length == 0) {
      return [];
    }

    size_t start = lowerBoundIndex(from);
    size_t end = upperBoundIndex(to);

    if (start >= end) {
      return [];
    }

    return _points[start .. end].dup;
  }

  override TimePoint latest() {
    if (_points.length == 0) {
      throw new InvalidPointException("Series has no points");
    }
    return _points[$ - 1];
  }

  override size_t count() const {
    return _points.length;
  }

  private size_t lowerBoundIndex(SysTime target) const {
    size_t left = 0;
    size_t right = _points.length;

    while (left < right) {
      size_t mid = (left + right) / 2;
      if (_points[mid].timestamp < target) {
        left = mid + 1;
      } else {
        right = mid;
      }
    }

    return left;
  }

  private size_t upperBoundIndex(SysTime target) const {
    size_t left = 0;
    size_t right = _points.length;

    while (left < right) {
      size_t mid = (left + right) / 2;
      if (_points[mid].timestamp <= target) {
        left = mid + 1;
      } else {
        right = mid;
      }
    }

    return left;
  }
}

/// Time series database implementation
class TimeSeriesDatabase : ITimeSeriesDatabase {
  private {
    string _name;
    TimeSeries[string] _series;
  }

  private struct AggState {
    double min;
    double max;
    double sum;
    ulong count;
    bool initialized;
  }

  this(string name = "tsdb") {
    _name = name;
  }

  string name() const {
    return _name;
  }

  override ITimeSeries createSeries(string name, string[string] tags) {
    auto key = buildSeriesKey(name, tags);
    if (key in _series) {
      throw new DuplicateSeriesException(name, tags);
    }
    auto series = new TimeSeries(name, tags);
    _series[key] = series;
    return series;
  }

  override ITimeSeries getSeries(string name, string[string] tags) {
    auto key = buildSeriesKey(name, tags);
    if (key !in _series) {
      throw new SeriesNotFoundException(name, tags);
    }
    return _series[key];
  }

  override bool hasSeries(string name, string[string] tags) const {
    auto key = buildSeriesKey(name, tags);
    return (key in _series) !is null;
  }

  override void deleteSeries(string name, string[string] tags) {
    auto key = buildSeriesKey(name, tags);
    if (key !in _series) {
      throw new SeriesNotFoundException(name, tags);
    }
    _series.remove(key);
  }

  override string[] listSeries() const {
    auto keys = _series.keys.dup;
    keys.sort();
    return keys;
  }

  override void writePoint(string name, string[string] tags, TimePoint point) {
    auto series = ensureSeries(name, tags);
    series.addPoint(point);
  }

  override void writePoints(string name, string[string] tags, TimePoint[] points) {
    auto series = ensureSeries(name, tags);
    series.addPoints(points);
  }

  override TimePoint[] query(string name, string[string] tags, SysTime from, SysTime to) {
    auto series = getSeries(name, tags);
    return series.queryRange(from, to);
  }

  override AggregationResult aggregate(string name, string[string] tags, SysTime from, SysTime to, Aggregation aggregation) {
    auto points = query(name, tags, from, to);
    return computeAggregation(points, aggregation, from, to);
  }

  override DownsamplePoint[] downsample(string name, string[string] tags, SysTime from, SysTime to, Duration interval, Aggregation aggregation) {
    if (interval.total!"hnsecs" <= 0) {
      throw new InvalidTimeRangeException("interval must be greater than zero");
    }

    auto points = query(name, tags, from, to);
    if (points.length == 0) {
      return [];
    }

    long origin = from.stdTime;
    long width = interval.total!"hnsecs";

    AggState[long] buckets;

    foreach (point; points) {
      long tick = point.timestamp.stdTime;
      long bucket = origin + ((tick - origin) / width) * width;

      auto state = bucket in buckets ? buckets[bucket] : AggState(0, 0, 0, 0, false);

      if (!state.initialized) {
        state.min = point.value;
        state.max = point.value;
        state.sum = point.value;
        state.count = 1;
        state.initialized = true;
      } else {
        state.min = state.min < point.value ? state.min : point.value;
        state.max = state.max > point.value ? state.max : point.value;
        state.sum += point.value;
        state.count++;
      }

      buckets[bucket] = state;
    }

    long[] bucketKeys;
    foreach (key; buckets.keys) {
      bucketKeys ~= key;
    }
    bucketKeys.sort();

    DownsamplePoint[] result;
    foreach (key; bucketKeys) {
      auto state = buckets[key];
      double value = finalizeAggregation(state, aggregation);
      result ~= DownsamplePoint(SysTime(key, from.timezone), value, state.count);
    }

    return result;
  }

  /// Enumerate series without parsing the opaque internal keys.
  TimeSeries[] allSeries() {
    return _series.values;
  }

  size_t seriesCount() const {
    return _series.length;
  }

  size_t totalPoints() const {
    size_t total = 0;
    foreach (series; _series) {
      total += series.count();
    }
    return total;
  }

  private TimeSeries ensureSeries(string name, string[string] tags) {
    auto key = buildSeriesKey(name, tags);
    if (key !in _series) {
      auto series = new TimeSeries(name, tags);
      _series[key] = series;
    }
    return _series[key];
  }

  string buildSeriesKey(string name, string[string] tags) const {
    // Length prefixes prevent aliases even when tags contain '=', ';' or '|'.
    auto keys = tags.keys;
    keys.sort();
    string result = name.length.to!string ~ ":" ~ name;
    foreach (key; keys) {
      auto value = tags[key];
      result ~= key.length.to!string ~ ":" ~ key ~ value.length.to!string ~ ":" ~ value;
    }
    return result;
  }

  private AggregationResult computeAggregation(TimePoint[] points, Aggregation aggregation, SysTime from, SysTime to) {
    AggregationResult result;
    result.aggregation = aggregation;
    result.from = from;
    result.to = to;
    result.count = cast(ulong)points.length;

    if (points.length == 0) {
      result.value = 0.0;
      return result;
    }

    double min = double.max;
    double max = -double.max;
    double sum = 0.0;

    foreach (point; points) {
      min = min < point.value ? min : point.value;
      max = max > point.value ? max : point.value;
      sum += point.value;
    }

    final switch (aggregation) {
      case Aggregation.MIN:
        result.value = min;
        break;
      case Aggregation.MAX:
        result.value = max;
        break;
      case Aggregation.SUM:
        result.value = sum;
        break;
      case Aggregation.COUNT:
        result.value = cast(double)points.length;
        break;
      case Aggregation.AVG:
        result.value = sum / points.length;
        break;
    }

    return result;
  }

  private double finalizeAggregation(AggState state, Aggregation aggregation) const {
    final switch (aggregation) {
      case Aggregation.MIN:
        return state.min;
      case Aggregation.MAX:
        return state.max;
      case Aggregation.SUM:
        return state.sum;
      case Aggregation.COUNT:
        return cast(double)state.count;
      case Aggregation.AVG:
        return state.sum / state.count;
    }
  }

}
unittest {
  import std.exception : assertThrown;
  auto db = new TimeSeriesDatabase;
  auto t = SysTime(100);
  auto tags = ["a":"b;c=d"];
  auto series = new TimeSeries("m", tags);
  auto snapshot = series.tags();
  snapshot["a"] = "modified";
  assert(series.tags()["a"] == "b;c=d");
  db.writePoints("m", tags, [TimePoint(t + 1.seconds, 3), TimePoint(t, 1), TimePoint(t, 2)]);
  assert(!db.hasSeries("m", ["a":"b", "c":"d"]));
  assert(!db.hasSeries("m|a=b;c=d", null));
  auto copy = db.query("m", tags, t, t);
  assert(copy.length == 2 && copy[0].value == 1 && copy[1].value == 2);
  copy[0].value = 100;
  assert(db.aggregate("m", tags, t, t, Aggregation.AVG).value == 1.5);
  auto buckets = db.downsample("m", tags, t, t + 1.seconds, 1.seconds, Aggregation.SUM);
  assert(buckets.length == 2 && buckets[0].value == 3 && buckets[1].count == 1);
  assertThrown!InvalidPointException(db.writePoint("m", tags, TimePoint(t, double.nan)));
  assertThrown!InvalidTimeRangeException(db.query("m", tags, t + 1.seconds, t));
  assertThrown!InvalidTimeRangeException(db.downsample("m", tags, t, t, 0.seconds, Aggregation.SUM));
  db.deleteSeries("m", tags);
  assert(!db.hasSeries("m", tags));
}
