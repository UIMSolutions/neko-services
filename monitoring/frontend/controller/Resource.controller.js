sap.ui.define([
  "neko/monitoring/controller/BaseController",
  "sap/ui/model/json/JSONModel",
  "sap/ui/core/routing/History",
  "sap/m/MessageToast"
], function (BaseController, JSONModel, History, MessageToast) {
  "use strict";

  /** Object page of one monitored resource (GET {api}/resources/{id}/overview). */
  return BaseController.extend("neko.monitoring.controller.Resource", {
    onInit: function () {
      this.getView().setModel(new JSONModel({ busy: false }), "page");
      this.getView().setModel(new JSONModel({ checkName: "", items: [] }), "results");
      this.getRouter().getRoute("resource").attachPatternMatched(this._onMatched, this);
    },

    _onMatched: function (oEvent) {
      if (!this.getSession().isAuthenticated()) {
        return;
      }
      this._sId = oEvent.getParameter("arguments").id;
      this.getModel("page").setData({ busy: true });
      this._load();
    },

    _load: function () {
      var oModel = this.getModel("page");
      oModel.setProperty("/busy", true);
      return this.api("/resources/" + encodeURIComponent(this._sId) + "/overview")
        .then(function (oData) {
          oData.busy = false;
          oModel.setData(oData);
        })
        .catch(function (oError) {
          oModel.setProperty("/busy", false);
          this.showError(oError);
        }.bind(this));
    },

    onRefresh: function () {
      this._load();
    },

    onRunCheck: function (oEvent) {
      var oCheck = oEvent.getSource().getBindingContext("page").getObject();
      this.api("/checks/" + encodeURIComponent(oCheck.id) + "/run", { method: "POST" })
        .then(function (oResult) {
          MessageToast.show(this.getText("checkResult", [oCheck.name, oResult.status, oResult.message]));
          this._load();
        }.bind(this)).catch(this.showError.bind(this));
    },

    onShowResults: function (oEvent) {
      var oCheck = oEvent.getSource().getBindingContext("page").getObject();
      Promise.all([
        this.api("/checks/" + encodeURIComponent(oCheck.id) + "/results?top=50"),
        this.loadFragment("CheckResultsDialog")
      ]).then(function (aResults) {
        this.getModel("results").setData({ checkName: oCheck.name, items: aResults[0].value });
        aResults[1].open();
      }.bind(this)).catch(this.showError.bind(this));
    },

    onCloseResults: function () {
      this.byId("checkResultsDialog").close();
    },

    /** Open the metrics tab filtered to this resource (and metric). */
    onMetricPress: function (oEvent) {
      this._openMetrics(oEvent.getSource().getBindingContext("page").getProperty("name"));
    },

    onShowMetrics: function () {
      this._openMetrics("");
    },

    _openMetrics: function (sName) {
      var oUi = this.getOwnerComponent().getModel("ui");
      oUi.setProperty("/metricFilter", { resourceId: this._sId, name: sName });
      this.getRouter().navTo("main", { tab: "metrics" });
    },

    onNavBack: function () {
      if (History.getInstance().getPreviousHash() !== undefined) {
        window.history.go(-1);
      } else {
        this.getRouter().navTo("main", { tab: "resources" }, true);
      }
    }
  });
});
