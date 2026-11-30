sap.ui.define([
  "sap/ui/core/library",
  "sap/ui/core/format/DateFormat"
], function (coreLibrary, DateFormat) {
  "use strict";

  var ValueState = coreLibrary.ValueState;
  var oDateTime = DateFormat.getDateTimeInstance({ pattern: "yyyy-MM-dd HH:mm:ss.SSS" });

  return {
    /** Epoch milliseconds (number or Int64 string) → "yyyy-MM-dd HH:mm:ss.SSS". */
    timestamp: function (vMillis) {
      // OData Int64 arrives as string (IEEE754Compatible); drop grouping separators defensively
      var iMillis = typeof vMillis === "string" ? parseInt(vMillis.replace(/[^\d-]/g, ""), 10) : vMillis;
      if (!iMillis) {
        return "";
      }
      return oDateTime.format(new Date(iMillis));
    },

    /** Log level → ValueState for ObjectStatus. */
    levelState: function (sLevel) {
      switch (sLevel) {
        case "fatal":
        case "error": return ValueState.Error;
        case "warning": return ValueState.Warning;
        case "info": return ValueState.Information;
        default: return ValueState.None;
      }
    },

    /** Alert severity → ValueState. */
    severityState: function (sSeverity) {
      switch (sSeverity) {
        case "critical":
        case "error": return ValueState.Error;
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
      var iMs = typeof vMs === "string" ? parseInt(vMs, 10) : vMs;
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
    },

    /** Truthy check usable in expression-less bindings. */
    isNotEmpty: function (v) {
      return Array.isArray(v) ? v.length > 0 : !!v;
    }
  };
});
