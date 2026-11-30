sap.ui.define([
  "neko/monitoring/controller/BaseController",
  "sap/ui/model/Filter",
  "sap/ui/model/FilterOperator",
  "sap/m/MessageBox",
  "sap/m/MessageToast"
], function (BaseController, Filter, FilterOperator, MessageBox, MessageToast) {
  "use strict";

  var REFRESH_INTERVAL_MS = 30000;

  /** Fields maintained by the server: removed before editing a configuration object. */
  var READ_ONLY_FIELDS = ["id", "tenantId", "createdAt", "updatedAt", "createdBy", "summary",
    "health", "healthChangedAt", "lastSeenAt",
    "lastStatus", "lastMessage", "lastRunAt", "lastResponseTimeMs", "consecutiveFailures",
    "lastError", "lastDeliveryAt", "isCustom"];

  /** Templates for new configuration objects (see /api/v1/meta/enums for allowed values). */
  var TEMPLATES = {
    "resources": {
      name: "", description: "", resourceType: "javaApplication", state: "started", url: "https://",
      runtime: "", region: "", subaccount: "", instanceCount: 1, tags: []
    },
    "metric-definitions": {
      name: "custom.metric", displayName: "", description: "", category: "custom", unit: "none",
      aggregation: "average", isEnabled: true
    },
    "checks": {
      name: "", description: "", resourceId: "", checkType: "availability", isEnabled: true, intervalSeconds: 60,
      url: "https://", httpMethod: "GET", expectedStatus: "", expectedResponseContains: "",
      warningThreshold: 1000, criticalThreshold: 5000, thresholdOperator: "greaterThan", channelIds: []
    },
    "alert-rules": {
      name: "", description: "", metricName: "cpu.usage", resourceId: "", operator_: "greaterThan",
      aggregation: "average", warningEnabled: true, warningThreshold: 70, criticalEnabled: true, criticalThreshold: 90,
      evaluationPeriodSeconds: 300, consecutiveBreaches: 1, autoResolve: true, channelIds: [], isEnabled: true
    },
    "channels": {
      name: "", description: "", channelType: "webhook", state: "active", emailRecipients: [],
      emailSubjectPrefix: "[Monitoring]", url: "https://", secret: "", slackChannel: "", minSeverity: "warning"
    }
  };

  return BaseController.extend("neko.monitoring.controller.Main", {
    onInit: function () {
      this.getRouter().getRoute("main").attachPatternMatched(this._onMatched, this);
      this.getRouter().attachRouteMatched(function (oEvent) {
        if (oEvent.getParameter("name") !== "main") {
          this._stopAutoRefresh();
        }
      }, this);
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
      // the resource list resolves ids to names on every tab
      this.loadResourceList().then(function () {
        this._loadTab(sTab);
      }.bind(this));
      this.loadDashboard();
      this._startAutoRefresh();
    },

    onTabSelect: function (oEvent) {
      this.getRouter().navTo("main", { tab: oEvent.getParameter("key") }, true);
    },

    _loadTab: function (sTab) {
      switch (sTab) {
        case "metrics": this._refreshMetrics(); break;
        case "checks": this.loadChecks(); break;
        case "alerts": this.loadAlerts(); break;
        case "config": this.loadConfig(); break;
        case "users": this.loadUsers(); break;
        default: break;
      }
    },

    _startAutoRefresh: function () {
      this._stopAutoRefresh();
      this._iRefresh = setInterval(function () {
        if (!this.getSession().isAuthenticated()) {
          return;
        }
        this.loadDashboard();
        var sTab = this._ui().getProperty("/selectedTab");
        if (sTab === "checks" || sTab === "alerts") {
          this._loadTab(sTab);
        }
      }.bind(this), REFRESH_INTERVAL_MS);
    },

    _stopAutoRefresh: function () {
      clearInterval(this._iRefresh);
    },

    /** Formatter: resource id → name (falls back to the id). */
    resourceName: function (sId, aResources) {
      if (!sId) {
        return "";
      }
      var oMatch = (aResources || []).filter(function (r) { return r.id === sId; })[0];
      return oMatch ? oMatch.name : sId;
    },

    // ── Overview ───────────────────────────────────────────────────────────

    loadDashboard: function () {
      return this.api("/dashboard").then(function (oData) {
        this._ui().setProperty("/dashboard", oData);
      }.bind(this)).catch(this.showError.bind(this));
    },

    onTileResources: function () { this.getRouter().navTo("main", { tab: "resources" }); },
    onTileChecks: function () { this.getRouter().navTo("main", { tab: "checks" }); },
    onTileMetrics: function () { this.getRouter().navTo("main", { tab: "metrics" }); },
    onShowAlerts: function () { this.getRouter().navTo("main", { tab: "alerts" }); },

    onTileRules: function () {
      this._ui().setProperty("/resourceKind", "alert-rules");
      this.getRouter().navTo("main", { tab: "config" });
    },

    // ── Resources ──────────────────────────────────────────────────────────

    loadResourceList: function () {
      return this.api("/resources").then(function (oData) {
        this._aAllResources = oData.value || [];
        this._applyResourceFilter();
      }.bind(this)).catch(this.showError.bind(this));
    },

    onResourceSearch: function (oEvent) {
      this._ui().setProperty("/resourceFilter", oEvent.getParameter("newValue") || "");
      this._applyResourceFilter();
    },

    /** The list tab is filtered client-side; /resources keeps all entries for name lookup. */
    _applyResourceFilter: function () {
      var sQuery = (this._ui().getProperty("/resourceFilter") || "").toLowerCase();
      var aAll = this._aAllResources || [];
      this._ui().setProperty("/resources", aAll);
      var oBinding = this.byId("resourceList").getBinding("items");
      if (oBinding) {
        oBinding.filter(sQuery ? [new Filter({
          filters: ["name", "description", "resourceType", "runtime"].map(function (sPath) {
            return new Filter(sPath, FilterOperator.Contains, sQuery);
          }),
          and: false
        })] : []);
      }
    },

    onResourcePress: function (oEvent) {
      var sId = oEvent.getSource().getBindingContext("ui").getProperty("id");
      this.getRouter().navTo("resource", { id: sId });
    },

    onAlertResourcePress: function (oEvent) {
      var sId = oEvent.getSource().getBindingContext("ui").getProperty("resourceId");
      if (sId) {
        this.getRouter().navTo("resource", { id: sId });
      }
    },

    onCheckResourcePress: function (oEvent) {
      this.onAlertResourcePress(oEvent);
    },

    onCreateMonitoredResource: function () {
      this._openResourceDialog("resources", "", TEMPLATES.resources, this.getText("createTitle"));
    },

    // ── Metrics (OData v4) ─────────────────────────────────────────────────

    _metricFilters: function () {
      var oFilter = this._ui().getProperty("/metricFilter");
      var aFilters = [];
      if (oFilter.resourceId) {
        aFilters.push(new Filter("resourceId", FilterOperator.EQ, oFilter.resourceId));
      }
      if (oFilter.name) {
        aFilters.push(new Filter("name", FilterOperator.EQ, oFilter.name.trim()));
      }
      return aFilters;
    },

    _refreshMetrics: function () {
      var oBinding = this.byId("metricTable").getBinding("items");
      if (!oBinding) {
        return;
      }
      oBinding.filter(this._metricFilters());
      if (oBinding.isSuspended()) {
        oBinding.resume();
      } else {
        oBinding.refresh();
      }
    },

    onMetricSearch: function () {
      this._refreshMetrics();
    },

    onClearMetricResource: function () {
      this._ui().setProperty("/metricFilter/resourceId", "");
      this._refreshMetrics();
    },

    onMetricsReceived: function () {
      var oBinding = this.byId("metricTable").getBinding("items");
      var iCount = oBinding && oBinding.getCount();
      this.byId("metricTableTitle").setText(this.getText("metricsTitleCount", [iCount === undefined ? "…" : iCount]));
    },

    // ── Health checks ──────────────────────────────────────────────────────

    loadChecks: function () {
      return this.api("/checks").then(function (oData) {
        this._ui().setProperty("/checks", oData.value);
      }.bind(this)).catch(this.showError.bind(this));
    },

    onRunCheck: function (oEvent) {
      var oCheck = oEvent.getSource().getBindingContext("ui").getObject();
      this.api("/checks/" + encodeURIComponent(oCheck.id) + "/run", { method: "POST" })
        .then(function (oResult) {
          MessageToast.show(this.getText("checkResult", [oCheck.name, oResult.status, oResult.message]));
          this.loadChecks();
          this.loadDashboard();
        }.bind(this)).catch(this.showError.bind(this));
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
          this.loadDashboard();
        }.bind(this)).catch(this.showError.bind(this));
    },

    onEvaluateRules: function () {
      this.api("/alerts/evaluate", { method: "POST" })
        .then(function (oResult) {
          MessageToast.show(this.getText("alertsEvaluated", [oResult.alertsRaisedOrUpdated]));
          this.loadAlerts();
          this.loadDashboard();
        }.bind(this)).catch(this.showError.bind(this));
    },

    // ── Configuration ──────────────────────────────────────────────────────

    loadConfig: function () {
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
      var aResources = this._ui().getProperty("/resources");
      switch (sKind) {
        case "resources":
          return o.resourceType + " · " + o.state + " · " + o.health;
        case "metric-definitions":
          return o.category + " · " + o.unit + " · " + o.aggregation
            + (o.isCustom ? "" : " · " + this.getText("builtIn")) + (o.isEnabled ? "" : " · " + this.getText("disabled"));
        case "checks":
          return o.checkType + " · " + this.resourceName(o.resourceId, aResources) + " · " + o.intervalSeconds + " s · "
            + o.lastStatus + (o.isEnabled ? "" : " · " + this.getText("disabled"));
        case "alert-rules":
          return o.aggregation + "(" + o.metricName + ") "
            + (o.criticalEnabled ? "crit " + o.criticalThreshold : "") + (o.warningEnabled ? " warn " + o.warningThreshold : "")
            + " · " + (o.resourceId ? this.resourceName(o.resourceId, aResources) : this.getText("allResources"))
            + (o.isEnabled ? "" : " · " + this.getText("disabled"));
        case "channels":
          return o.channelType + " · " + (o.channelType === "email" ? (o.emailRecipients || []).join(", ") : o.url)
            + " · " + o.state + (o.lastError ? " (" + o.lastError + ")" : "");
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
          this._afterChange(oDialog.kind);
        }.bind(this))
        .catch(function (oError) {
          this._ui().setProperty("/dialog/error", this.errorText(oError));
        }.bind(this));
    },

    onDeleteResource: function (oEvent) {
      var oObject = oEvent.getSource().getBindingContext("ui").getObject();
      var sKind = this._ui().getProperty("/resourceKind");
      var sText = sKind === "resources" ? this.getText("confirmDeleteResource", [oObject.name])
        : this.getText("confirmDelete", [oObject.name]);
      MessageBox.confirm(sText, {
        onClose: function (sAction) {
          if (sAction !== MessageBox.Action.OK) {
            return;
          }
          this.api("/" + sKind + "/" + encodeURIComponent(oObject.id), { method: "DELETE" })
            .then(function () {
              MessageToast.show(this.getText("deleted"));
              this._afterChange(sKind);
            }.bind(this)).catch(this.showError.bind(this));
        }.bind(this)
      });
    },

    _afterChange: function (sKind) {
      var pResources = sKind === "resources" ? this.loadResourceList() : Promise.resolve();
      pResources.then(function () {
        if (this._ui().getProperty("/selectedTab") === "config") {
          this.loadConfig();
        }
        if (sKind === "checks") {
          this.loadChecks();
        }
        this.loadDashboard();
      }.bind(this));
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
      ["ResourceDialog", "UserDialog", "PasswordDialog"].forEach(function (sName) {
        var oDialog = this.byId(sName.charAt(0).toLowerCase() + sName.slice(1));
        if (oDialog && oDialog.isOpen()) {
          oDialog.close();
        }
      }.bind(this));
    }
  });
});
