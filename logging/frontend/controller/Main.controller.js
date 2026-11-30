sap.ui.define([
  "neko/logging/controller/BaseController",
  "sap/ui/model/json/JSONModel",
  "sap/ui/model/Filter",
  "sap/ui/model/FilterOperator",
  "sap/m/MessageBox",
  "sap/m/MessageToast"
], function (BaseController, JSONModel, Filter, FilterOperator, MessageBox, MessageToast) {
  "use strict";

  var REFRESH_INTERVAL_MS = 30000;

  /** Fields maintained by the server: removed before editing a resource. */
  var READ_ONLY_FIELDS = ["id", "tenantId", "createdAt", "updatedAt", "createdBy", "processedCount",
    "droppedCount", "lastError", "lastDeliveryAt", "summary"];

  /** Templates for new configuration objects (see /api/v1/meta/enums for allowed values). */
  var TEMPLATES = {
    "streams": { name: "", description: "", sourceType: "application", retentionPolicyId: "", isActive: true },
    "alert-rules": {
      name: "", description: "", condition: "contains", field: "message", pattern: "", minLevel: "warning",
      streamId: "", thresholdValue: 0, thresholdOperator: "gt", evaluationWindowSeconds: 300,
      suppressWhileOpen: true, severity: "warning", channelIds: [], isEnabled: true
    },
    "channels": {
      name: "", description: "", channelType: "webhook", state: "active", emailRecipients: [],
      emailSubjectPrefix: "[Logging]", url: "https://", secret: "", slackChannel: ""
    },
    "pipelines": {
      name: "", description: "", sourceType: "custom", format: "json", targetStreamId: "", isActive: true,
      processors: [{ type: "redact", name: "mask card numbers", config: "\\d{4}-\\d{4}-\\d{4}-\\d{4}", order: 1 }]
    },
    "dashboards": {
      name: "", description: "", isDefault: false,
      panels: [{ id: "p1", title: "Errors", panelType: "logView", query: "level:error", positionX: 0, positionY: 0, width: 6, height: 4 }]
    },
    "retention": { name: "", description: "", dataType: "all", retentionDays: 30, isDefault: false, isActive: true }
  };

  return BaseController.extend("neko.services.logging.controller.Main", {
    onInit: function () {
      this.getRouter().getRoute("main").attachPatternMatched(this._onMatched, this);
      this.getRouter().attachRouteMatched(function (oEvent) {
        if (oEvent.getParameter("name") !== "main") {
          this._stopAutoRefresh();
        }
      }, this);
      this.getView().setModel(new JSONModel({ traceId: "", spans: [] }), "trace");
    },

    onExit: function () {
      this._stopAutoRefresh();
    },

    _ui: function () {
      return this.getOwnerComponent().getModel("ui");
    },

    _onMatched: function (oEvent) {
      if (!this.getSession().isAuthenticated()) {
        return;
      }
      var sTab = oEvent.getParameter("arguments").tab || "overview";
      if (sTab === "users" && !this.getSession().getModel().getProperty("/canAdmin")) {
        sTab = "overview";
      }
      this._ui().setProperty("/selectedTab", sTab);
      this._loadTab(sTab);
      this.loadOverview();
      this._startAutoRefresh();
    },

    onTabSelect: function (oEvent) {
      this.getRouter().navTo("main", { tab: oEvent.getParameter("key") }, true);
    },

    _loadTab: function (sTab) {
      switch (sTab) {
        case "logs": this._refreshLogs(); break;
        case "traces": this.loadTraces(); break;
        case "alerts": this.loadAlerts(); break;
        case "config": this.loadResources(); break;
        case "users": this.loadUsers(); break;
        default: break;
      }
    },

    _startAutoRefresh: function () {
      this._stopAutoRefresh();
      this._iRefresh = setInterval(function () {
        if (this.getSession().isAuthenticated()) {
          this.loadOverview();
        }
      }.bind(this), REFRESH_INTERVAL_MS);
    },

    _stopAutoRefresh: function () {
      clearInterval(this._iRefresh);
    },

    // ── Overview ───────────────────────────────────────────────────────────

    loadOverview: function () {
      return this.api("/overview").then(function (oData) {
        this._ui().setProperty("/overview", oData);
      }.bind(this)).catch(this.showError.bind(this));
    },

    onTileLogs: function () {
      this._ui().setProperty("/logFilter/level", "");
      this.getRouter().navTo("main", { tab: "logs" });
    },

    onTileErrors: function () {
      this._ui().setProperty("/logFilter/level", "error");
      this.getRouter().navTo("main", { tab: "logs" });
    },

    onTileTraces: function () {
      this.getRouter().navTo("main", { tab: "traces" });
    },

    onShowAlerts: function () {
      this.getRouter().navTo("main", { tab: "alerts" });
    },

    onRecentErrorPress: function (oEvent) {
      var sId = oEvent.getSource().getBindingContext("ui").getProperty("id");
      this.getRouter().navTo("logEntry", { id: sId });
    },

    // ── Logs (OData v4) ────────────────────────────────────────────────────

    _logFilters: function () {
      var oFilter = this._ui().getProperty("/logFilter");
      var aFilters = [];
      if (oFilter.query) {
        aFilters.push(new Filter("message", FilterOperator.Contains, oFilter.query));
      }
      if (oFilter.level) {
        aFilters.push(new Filter("level", FilterOperator.EQ, oFilter.level));
      }
      if (oFilter.traceId) {
        aFilters.push(new Filter("traceId", FilterOperator.EQ, oFilter.traceId));
      }
      return aFilters;
    },

    _refreshLogs: function () {
      var oBinding = this.byId("logTable").getBinding("items");
      if (!oBinding) {
        return;
      }
      oBinding.filter(this._logFilters());
      if (oBinding.isSuspended()) {
        oBinding.resume();
      } else {
        oBinding.refresh();
      }
    },

    onLogSearch: function () {
      this._refreshLogs();
    },

    onClearTraceFilter: function () {
      this._ui().setProperty("/logFilter/traceId", "");
      this._refreshLogs();
    },

    onLogsReceived: function () {
      var oBinding = this.byId("logTable").getBinding("items");
      var iCount = oBinding && oBinding.getCount();
      this.byId("logTableTitle").setText(this.getText("logsTitleCount", [iCount === undefined ? "…" : iCount]));
    },

    onLogPress: function (oEvent) {
      var sId = oEvent.getSource().getBindingContext().getProperty("id");
      this.getRouter().navTo("logEntry", { id: sId });
    },

    // ── Traces ─────────────────────────────────────────────────────────────

    loadTraces: function () {
      return this.api("/traces?top=100").then(function (oData) {
        this._ui().setProperty("/traces", oData.value);
      }.bind(this)).catch(this.showError.bind(this));
    },

    onTracePress: function (oEvent) {
      var sTraceId = oEvent.getSource().getBindingContext("ui").getProperty("traceId");
      Promise.all([this.api("/traces/" + encodeURIComponent(sTraceId)), this.loadFragment("TraceDialog")])
        .then(function (aResults) {
          this.getModel("trace").setData({ traceId: sTraceId, spans: aResults[0].value });
          aResults[1].open();
        }.bind(this)).catch(this.showError.bind(this));
    },

    onTraceLogs: function () {
      this._ui().setProperty("/logFilter/traceId", this.getModel("trace").getProperty("/traceId"));
      this.onCloseDialog();
      this.getRouter().navTo("main", { tab: "logs" });
    },

    // ── Alerts ─────────────────────────────────────────────────────────────

    loadAlerts: function () {
      var sState = this._ui().getProperty("/alertStateFilter");
      return this.api("/alerts?state=" + encodeURIComponent(sState)).then(function (oData) {
        this._ui().setProperty("/alerts", oData.value);
      }.bind(this)).catch(this.showError.bind(this));
    },

    onAcknowledge: function (oEvent) {
      this._alertAction(oEvent, "acknowledge", "alertAcknowledged");
    },

    onResolve: function (oEvent) {
      this._alertAction(oEvent, "resolve", "alertResolved");
    },

    _alertAction: function (oEvent, sAction, sToast) {
      var sId = oEvent.getSource().getBindingContext("ui").getProperty("id");
      this.api("/alerts/" + encodeURIComponent(sId) + "/" + sAction, { method: "POST" })
        .then(function () {
          MessageToast.show(this.getText(sToast));
          this.loadAlerts();
          this.loadOverview();
        }.bind(this)).catch(this.showError.bind(this));
    },

    // ── Configuration resources ────────────────────────────────────────────

    loadResources: function () {
      var sKind = this._ui().getProperty("/resourceKind");
      return this.api("/" + sKind).then(function (oData) {
        var aItems = (oData.value || []).map(function (o) {
          o.summary = this._summary(sKind, o);
          return o;
        }.bind(this));
        this._ui().setProperty("/currentResources", aItems);
      }.bind(this)).catch(this.showError.bind(this));
    },

    _summary: function (sKind, o) {
      switch (sKind) {
        case "streams":
          return o.sourceType + (o.isActive ? "" : " · " + this.getText("inactive"));
        case "alert-rules":
          return o.condition + " " + (o.pattern ? "'" + o.pattern + "' " : "") + "→ " + o.severity
            + (o.isEnabled ? "" : " · " + this.getText("disabled"));
        case "channels":
          return o.channelType + " · " + (o.channelType === "email" ? (o.emailRecipients || []).join(", ") : o.url)
            + " · " + o.state + (o.lastError ? " (" + o.lastError + ")" : "");
        case "pipelines":
          return o.sourceType + "/" + o.format + " · " + (o.processors || []).length + " " + this.getText("processors")
            + " · " + o.processedCount + "/" + o.droppedCount;
        case "dashboards":
          return (o.panels || []).length + " " + this.getText("panels") + (o.isDefault ? " · " + this.getText("default") : "");
        case "retention":
          return o.retentionDays + " " + this.getText("days") + " · " + o.dataType + (o.isDefault ? " · " + this.getText("default") : "");
        default:
          return "";
      }
    },

    onCreateResource: function () {
      var sKind = this._ui().getProperty("/resourceKind");
      this._openResourceDialog(sKind, "", TEMPLATES[sKind], this.getText("createTitle"));
    },

    onEditResource: function (oEvent) {
      var sKind = this._ui().getProperty("/resourceKind");
      var oObject = Object.assign({}, oEvent.getSource().getBindingContext("ui").getObject());
      var sId = oObject.id;
      READ_ONLY_FIELDS.forEach(function (f) { delete oObject[f]; });
      this._openResourceDialog(sKind, sId, oObject, this.getText("editTitle"));
    },

    _openResourceDialog: function (sKind, sId, oObject, sTitle) {
      this._ui().setProperty("/dialog", {
        kind: sKind, id: sId, title: sTitle, error: "",
        json: JSON.stringify(oObject, null, 2)
      });
      this.loadFragment("ResourceDialog").then(function (oDialog) { oDialog.open(); });
    },

    onSaveResource: function () {
      var oDialog = this._ui().getProperty("/dialog");
      var oBody;
      try {
        oBody = JSON.parse(oDialog.json);
      } catch (e) {
        this._ui().setProperty("/dialog/error", this.getText("invalidJson", [e.message]));
        return;
      }
      var sPath = "/" + oDialog.kind + (oDialog.id ? "/" + encodeURIComponent(oDialog.id) : "");
      this.api(sPath, { method: oDialog.id ? "PATCH" : "POST", body: oBody })
        .then(function () {
          this.onCloseDialog();
          MessageToast.show(this.getText("saved"));
          this.loadResources();
          this.loadOverview();
        }.bind(this))
        .catch(function (oError) {
          this._ui().setProperty("/dialog/error", this.errorText(oError));
        }.bind(this));
    },

    onDeleteResource: function (oEvent) {
      var oObject = oEvent.getSource().getBindingContext("ui").getObject();
      var sKind = this._ui().getProperty("/resourceKind");
      MessageBox.confirm(this.getText("confirmDelete", [oObject.name]), {
        onClose: function (sAction) {
          if (sAction !== MessageBox.Action.OK) {
            return;
          }
          this.api("/" + sKind + "/" + encodeURIComponent(oObject.id), { method: "DELETE" })
            .then(function () {
              MessageToast.show(this.getText("deleted"));
              this.loadResources();
            }.bind(this)).catch(this.showError.bind(this));
        }.bind(this)
      });
    },

    // ── Users (admin) ──────────────────────────────────────────────────────

    loadUsers: function () {
      return this.api("/users").then(function (oData) {
        this._ui().setProperty("/users", oData.value);
      }.bind(this)).catch(this.showError.bind(this));
    },

    onCreateUser: function () {
      this._ui().setProperty("/userDraft", { userName: "", displayName: "", email: "", password: "", roles: ["viewer"] });
      this._ui().setProperty("/dialog/error", "");
      this.loadFragment("UserDialog").then(function (oDialog) { oDialog.open(); });
    },

    onSaveUser: function () {
      this.api("/users", { method: "POST", body: this._ui().getProperty("/userDraft") })
        .then(function () {
          this.onCloseDialog();
          MessageToast.show(this.getText("saved"));
          this.loadUsers();
        }.bind(this))
        .catch(function (oError) {
          this._ui().setProperty("/dialog/error", this.errorText(oError));
        }.bind(this));
    },

    onToggleUser: function (oEvent) {
      var oUser = oEvent.getSource().getBindingContext("ui").getObject();
      this._patchUser(oUser, { isActive: !oUser.isActive });
    },

    onUnlockUser: function (oEvent) {
      this._patchUser(oEvent.getSource().getBindingContext("ui").getObject(), { unlock: true });
    },

    _patchUser: function (oUser, oChanges) {
      this.api("/users/" + encodeURIComponent(oUser.id), { method: "PATCH", body: oChanges })
        .then(this.loadUsers.bind(this)).catch(this.showError.bind(this));
    },

    onDeleteUser: function (oEvent) {
      var oUser = oEvent.getSource().getBindingContext("ui").getObject();
      MessageBox.confirm(this.getText("confirmDelete", [oUser.userName]), {
        onClose: function (sAction) {
          if (sAction === MessageBox.Action.OK) {
            this.api("/users/" + encodeURIComponent(oUser.id), { method: "DELETE" })
              .then(this.loadUsers.bind(this)).catch(this.showError.bind(this));
          }
        }.bind(this)
      });
    },

    // ── User menu / session ────────────────────────────────────────────────

    onAvatarPress: function (oEvent) {
      var oAvatar = oEvent.getSource();
      this.loadFragment("UserMenu").then(function (oSheet) { oSheet.openBy(oAvatar); });
    },

    onChangePassword: function () {
      this._ui().setProperty("/passwordDraft", { current: "", next: "", repeat: "" });
      this._ui().setProperty("/dialog/error", "");
      this.loadFragment("PasswordDialog").then(function (oDialog) { oDialog.open(); });
    },

    onSavePassword: function () {
      var oDraft = this._ui().getProperty("/passwordDraft");
      if (oDraft.next !== oDraft.repeat) {
        this._ui().setProperty("/dialog/error", this.getText("passwordMismatch"));
        return;
      }
      this.getSession().changePassword(oDraft.current, oDraft.next)
        .then(function () {
          this.onCloseDialog();
          MessageToast.show(this.getText("passwordChanged"));
        }.bind(this))
        .catch(function (oError) {
          this._ui().setProperty("/dialog/error", this.errorText(oError));
        }.bind(this));
    },

    onLogout: function () {
      this._logout(false);
    },

    onLogoutEverywhere: function () {
      this._logout(true);
    },

    _logout: function (bEverywhere) {
      this._stopAutoRefresh();
      this.getSession().logout(bEverywhere).then(function () {
        this.getRouter().navTo("login", {}, true);
      }.bind(this));
    },

    onCloseDialog: function () {
      ["ResourceDialog", "UserDialog", "PasswordDialog", "TraceDialog"].forEach(function (sName) {
        var oDialog = this.byId(sName.charAt(0).toLowerCase() + sName.slice(1));
        if (oDialog && oDialog.isOpen()) {
          oDialog.close();
        }
      }.bind(this));
    }
  });
});
