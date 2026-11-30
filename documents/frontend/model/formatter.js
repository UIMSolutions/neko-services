sap.ui.define([], function () {
  "use strict";

  var WRITE = ["write", "admin", "owner"];
  var ADMIN = ["admin", "owner"];

  var formatter = {
    /** 1536 → "1.5 KB" */
    bytes: function (iBytes) {
      var n = Number(iBytes) || 0;
      if (n < 1024) {
        return n + " B";
      }
      var aUnits = ["KB", "MB", "GB", "TB"];
      var i = -1;
      do {
        n /= 1024;
        i++;
      } while (n >= 1024 && i < aUnits.length - 1);
      return (n >= 10 ? n.toFixed(0) : n.toFixed(1)) + " " + aUnits[i];
    },

    /** epoch millis → localized date + time ("" for 0). */
    dateTime: function (iMillis) {
      if (!iMillis) {
        return "";
      }
      return new Date(Number(iMillis)).toLocaleString();
    },

    date: function (iMillis) {
      return iMillis ? new Date(Number(iMillis)).toLocaleDateString() : "";
    },

    /** ValueState of a document / repository / share status. */
    statusState: function (sStatus) {
      switch (sStatus) {
        case "active": return "Success";
        case "checkedOut": return "Warning";
        case "draft": return "Information";
        case "inactive": return "Warning";
        case "archived":
        case "expired":
        case "revoked": return "None";
        default: return "None";
      }
    },

    statusIcon: function (sStatus) {
      switch (sStatus) {
        case "checkedOut": return "sap-icon://locked";
        case "archived": return "sap-icon://inbox";
        case "draft": return "sap-icon://draw-rectangle";
        default: return "";
      }
    },

    /** Icon for a browse row / document by MIME type. */
    documentIcon: function (sKind, sMimeType, sCategory) {
      if (sKind === "folder") {
        return "sap-icon://folder-blank";
      }
      if (sCategory === "link") {
        return "sap-icon://chain-link";
      }
      if (sCategory === "reference") {
        return "sap-icon://share-2";
      }
      var s = sMimeType || "";
      if (s === "application/pdf") { return "sap-icon://pdf-attachment"; }
      if (/^image\//.test(s)) { return "sap-icon://attachment-photo"; }
      if (/^text\//.test(s) || s === "application/json" || s === "application/xml") { return "sap-icon://attachment-text-file"; }
      if (/word/.test(s)) { return "sap-icon://doc-attachment"; }
      if (/excel|spreadsheet|csv/.test(s)) { return "sap-icon://excel-attachment"; }
      if (/powerpoint|presentation/.test(s)) { return "sap-icon://ppt-attachment"; }
      if (/zip|compressed/.test(s)) { return "sap-icon://attachment-zip-file"; }
      return "sap-icon://document";
    },

    /** Can the content be shown inline by the browser? */
    previewable: function (sMimeType) {
      return ["application/pdf", "image/png", "image/jpeg", "image/gif", "image/webp", "text/plain"].indexOf(sMimeType) >= 0;
    },

    canWrite: function (sLevel) {
      return WRITE.indexOf(sLevel) >= 0;
    },

    canAdmin: function (sLevel) {
      return ADMIN.indexOf(sLevel) >= 0;
    },

    /** ["a", "b"] → "a, b" */
    list: function (aValues) {
      return (aValues || []).join(", ");
    },

    /** "a, b ,," → ["a", "b"] */
    parseList: function (sValue) {
      return String(sValue || "").split(",").map(function (s) { return s.trim(); }).filter(Boolean);
    },

    /** Number of a share's accesses + last access. */
    percent: function (iPart, iTotal) {
      return iTotal ? Math.round(100 * iPart / iTotal) : 0;
    }
  };
  return formatter;
});
