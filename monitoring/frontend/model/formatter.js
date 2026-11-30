sap.ui.define([
  "sap/ui/core/library",
  "sap/ui/core/format/DateFormat",
  "sap/ui/core/format/NumberFormat"
], function (coreLibrary, DateFormat, NumberFormat) {
  "use strict";

  var ValueState = coreLibrary.ValueState;
  var oDateTime = DateFormat.getDateTimeInstance({ pattern: "yyyy-MM-dd HH:mm:ss" });
  var oNumber = NumberFormat.getFloatInstance({ maxFractionDigits: 2, groupingEnabled: true });

  var UNIT_SUFFIX = {
    percent: " %", bytes: " B", kilobytes: " KB", megabytes: " MB", gigabytes: " GB",
    milliseconds: " ms", seconds: " s", count: "", countPerSecond: " /s", "boolean": "", none: ""
  };

  /** OData Int64 arrives as string (IEEE754Compatible). */
  function toNumber(v) {
    return typeof v === "string" ? parseFloat(v.replace(/[^\d.eE+-]/g, "")) : v;
  }

  return {
    /** Epoch milliseconds (number or Int64 string) → "yyyy-MM-dd HH:mm:ss". */
    timestamp: function (vMillis) {
      var iMillis = toNumber(vMillis);
      if (!iMillis) {
        return "";
      }
      return oDateTime.format(new Date(iMillis));
    },

    /** Epoch milliseconds → "12 s ago", "5 min ago", "3 h ago", "2 d ago" ("" for 0). */
    relative: function (vMillis, iNow) {
      var iMillis = toNumber(vMillis);
      if (!iMillis) {
        return "";
      }
      var iDiff = Math.max(0, Math.round(((iNow || Date.now()) - iMillis) / 1000));
      if (iDiff < 60) { return iDiff + " s ago"; }
      if (iDiff < 3600) { return Math.floor(iDiff / 60) + " min ago"; }
      if (iDiff < 86400) { return Math.floor(iDiff / 3600) + " h ago"; }
      return Math.floor(iDiff / 86400) + " d ago";
    },

    /** Metric value with unit: (93.456, "percent") → "93.46 %". */
    metricValue: function (vValue, sUnit) {
      var fValue = toNumber(vValue);
      if (fValue === undefined || fValue === null || isNaN(fValue)) {
        return "";
      }
      return oNumber.format(fValue) + (UNIT_SUFFIX[sUnit] || "");
    },

    /** Check status / resource health → ValueState. */
    healthState: function (sStatus) {
      switch (sStatus) {
        case "ok": return ValueState.Success;
        case "warning": return ValueState.Warning;
        case "critical": return ValueState.Error;
        default: return ValueState.None;
      }
    },

    /** Check status / resource health → icon. */
    healthIcon: function (sStatus) {
      switch (sStatus) {
        case "ok": return "sap-icon://status-positive";
        case "warning": return "sap-icon://status-critical";
        case "critical": return "sap-icon://status-negative";
        case "disabled": return "sap-icon://status-inactive";
        default: return "sap-icon://question-mark";
      }
    },

    /** Alert severity → ValueState. */
    severityState: function (sSeverity) {
      switch (sSeverity) {
        case "fatal":
        case "critical": return ValueState.Error;
        case "warning": return ValueState.Warning;
        case "info": return ValueState.Information;
        default: return ValueState.None;
      }
    },

    /** Alert lifecycle state → ValueState. */
    alertState: function (sState) {
      switch (sState) {
        case "open": return ValueState.Error;
        case "acknowledged": return ValueState.Warning;
        case "resolved": return ValueState.Success;
        default: return ValueState.None;
      }
    },

    /** Milliseconds → "850 ms", "1.25 s", "2 min 5 s". */
    duration: function (vMs) {
      var iMs = toNumber(vMs);
      if (iMs === undefined || iMs === null || isNaN(iMs)) {
        return "";
      }
      if (iMs < 1000) {
        return iMs + " ms";
      }
      if (iMs < 60000) {
        return (Math.round(iMs / 10) / 100) + " s";
      }
      return Math.floor(iMs / 60000) + " min " + Math.round((iMs % 60000) / 1000) + " s";
    },

    /** ["a", "b"] → "a, b" */
    list: function (aValues) {
      return Array.isArray(aValues) ? aValues.join(", ") : "";
    }
  };
});
