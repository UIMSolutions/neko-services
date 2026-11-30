sap.ui.define([
  "sap/ui/model/json/JSONModel",
  "sap/ui/model/BindingMode",
  "sap/ui/Device"
], function (JSONModel, BindingMode, Device) {
  "use strict";

  return {
    createDeviceModel: function () {
      var oModel = new JSONModel(Device);
      oModel.setDefaultBindingMode(BindingMode.OneWay);
      return oModel;
    },

    /** Client-side view state (tab, filters, REST data, dialog drafts). */
    createViewStateModel: function () {
      return new JSONModel({
        selectedTab: "overview",
        busy: false,
        logFilter: { query: "", level: "" },
        overview: {},
        traces: [],
        alertStateFilter: "active",
        resources: { streams: [], "alert-rules": [], channels: [], pipelines: [], dashboards: [], retention: [] },
        resourceKind: "streams",
        users: [],
        enums: {},
        dialog: { title: "", kind: "", id: "", json: "", error: "" },
        userDraft: { userName: "", displayName: "", email: "", password: "", roles: ["viewer"] },
        passwordDraft: { current: "", next: "", repeat: "" }
      });
    }
  };
});
