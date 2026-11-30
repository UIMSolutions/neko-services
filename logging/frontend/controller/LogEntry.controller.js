sap.ui.define([
  "neko/logging/controller/BaseController",
  "sap/ui/model/json/JSONModel",
  "sap/ui/core/routing/History"
], function (BaseController, JSONModel, History) {
  "use strict";

  return BaseController.extend("neko.services.logging.controller.LogEntry", {
    onInit: function () {
      this.getView().setModel(new JSONModel({ busy: false }), "entry");
      this.getRouter().getRoute("logEntry").attachPatternMatched(this._onMatched, this);
    },

    _onMatched: function (oEvent) {
      if (!this.getSession().isAuthenticated()) {
        return;
      }
      var oModel = this.getModel("entry");
      oModel.setData({ busy: true });
      this.api("/logs/" + encodeURIComponent(oEvent.getParameter("arguments").id))
        .then(function (oEntry) {
          var mAttributes = oEntry.attributes || {};
          oEntry.attributeList = Object.keys(mAttributes).sort().map(function (k) {
            return { key: k, value: mAttributes[k] };
          });
          oEntry.busy = false;
          oModel.setData(oEntry);
        })
        .catch(function (oError) {
          oModel.setProperty("/busy", false);
          this.showError(oError);
        }.bind(this));
    },

    /** Show all log entries of the same trace. */
    onOpenTrace: function () {
      var sTrace = this.getModel("entry").getProperty("/traceId");
      this.getOwnerComponent().getModel("ui").setProperty("/logFilter/traceId", sTrace);
      this.getRouter().navTo("main", { tab: "logs" });
    },

    onNavBack: function () {
      if (History.getInstance().getPreviousHash() !== undefined) {
        window.history.go(-1);
      } else {
        this.getRouter().navTo("main", { tab: "logs" }, true);
      }
    }
  });
});
