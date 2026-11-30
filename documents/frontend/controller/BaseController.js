sap.ui.define([
  "sap/ui/core/mvc/Controller",
  "sap/ui/core/UIComponent",
  "sap/ui/core/Fragment",
  "sap/m/MessageBox",
  "sap/m/MessageToast",
  "neko/documents/model/formatter"
], function (Controller, UIComponent, Fragment, MessageBox, MessageToast, formatter) {
  "use strict";

  return Controller.extend("neko.services.documents.controller.BaseController", {
    formatter: formatter,

    getRouter: function () {
      return UIComponent.getRouterFor(this);
    },

    getModel: function (sName) {
      return this.getView().getModel(sName);
    },

    getText: function (sKey, aArgs) {
      return this.getOwnerComponent().getModel("i18n").getResourceBundle().getText(sKey, aArgs);
    },

    /** @returns {neko.services.documents.model.session} */
    getSession: function () {
      return this.getOwnerComponent().getSession();
    },

    /** Authenticated REST call (see model/session.js). */
    api: function (sPath, mOptions) {
      return this.getSession().fetchJson(sPath, mOptions);
    },

    /** Show a backend error (incl. validation details). */
    showError: function (oError) {
      if (oError && oError.status === 401) {
        return; // session expiry is handled by the component (→ login)
      }
      var sMessage = (oError && oError.message) || String(oError);
      var aDetails = (oError && oError.details) || [];
      MessageBox.error(sMessage, {
        details: aDetails.length ? aDetails.map(function (d) { return d.message; }).join("\n") : undefined
      });
    },

    /** Message text incl. validation details, for inline MessageStrips. */
    errorText: function (oError) {
      var aDetails = (oError && oError.details) || [];
      return aDetails.length ? aDetails.map(function (d) { return d.message; }).join("; ") : (oError && oError.message) || String(oError);
    },

    // ── texts for enumerations (i18n keys "<prefix>_<value>") ─────────────

    statusText: function (sStatus) {
      return sStatus ? this.getText("status_" + sStatus) : "";
    },

    levelText: function (sLevel) {
      return sLevel ? this.getText("level_" + sLevel) : "";
    },

    shareTypeText: function (sType) {
      return sType ? this.getText("shareType_" + sType) : "";
    },

    resourceTypeText: function (sType) {
      return sType ? this.getText("resourceType_" + sType) : "";
    },

    fileTypesText: function (aTypes) {
      return aTypes && aTypes.length ? aTypes.join(", ") : this.getText("anyFileType");
    },

    /** Navigate to the object page of the document of the pressed row. */
    onOpenDocument: function (oEvent) {
      var oItem = oEvent.getSource().getBindingContext("ui").getObject();
      this.getRouter().navTo("document", { id: oItem.documentId || oItem.id });
    },

    /** Escape a value for a URL query. */
    q: function (sValue) {
      return encodeURIComponent(sValue || "");
    },

    // ── move dialog (documents and folders) ───────────────────────────────

    /**
     * @param {{kind: string, id: string, name: string, repositoryId: string, folderId: string}} oItem
     * @param {function} fnDone called after a successful move
     */
    openMoveDialog: function (oItem, fnDone) {
      var oUi = this.getModel("ui");
      this._fnAfterMove = fnDone;
      oUi.setProperty("/dialog/error", "");
      oUi.setProperty("/moveDraft", {
        kind: oItem.kind, id: oItem.id, name: oItem.name,
        repositoryId: oItem.repositoryId, folderId: oItem.folderId || "", folders: []
      });
      var pRepos = oUi.getProperty("/repositories").length ? Promise.resolve()
        : this.api("/repositories").then(function (oData) { oUi.setProperty("/repositories", oData.value); });
      pRepos.then(this._loadMoveFolders.bind(this)).then(function () {
        return this.loadFragment("MoveDialog");
      }.bind(this)).then(function (oDialog) { oDialog.open(); }).catch(this.showError.bind(this));
    },

    onMoveRepositoryChange: function () {
      this.getModel("ui").setProperty("/moveDraft/folderId", "");
      this._loadMoveFolders();
    },

    _loadMoveFolders: function () {
      var oUi = this.getModel("ui");
      var oDraft = oUi.getProperty("/moveDraft");
      return this.api("/folders?all=true&repositoryId=" + this.q(oDraft.repositoryId)).then(function (oData) {
        var sSelfPath = null;
        oData.value.forEach(function (f) { if (oDraft.kind === "folder" && f.id === oDraft.id) { sSelfPath = f.path; } });
        var aFolders = [{ id: "", path: "/" }].concat(oData.value.filter(function (f) {
          // a folder cannot move into itself or below itself
          return sSelfPath === null || (f.path !== sSelfPath && f.path.indexOf(sSelfPath + "/") !== 0);
        }));
        oUi.setProperty("/moveDraft/folders", aFolders);
      });
    },

    onConfirmMove: function () {
      var oDraft = this.getModel("ui").getProperty("/moveDraft");
      var p = oDraft.kind === "folder"
        ? this.api("/folders/" + this.q(oDraft.id) + "/move", { method: "POST", body: { parentFolderId: oDraft.folderId } })
        : this.api("/documents/" + this.q(oDraft.id) + "/move", {
          method: "POST", body: { repositoryId: oDraft.repositoryId, folderId: oDraft.folderId }
        });
      p.then(function () {
        this.onCloseDialog();
        MessageToast.show(this.getText("moved", [oDraft.name]));
        if (this._fnAfterMove) {
          this._fnAfterMove();
        }
      }.bind(this)).catch(function (oError) {
        this.getModel("ui").setProperty("/dialog/error", this.errorText(oError));
      }.bind(this));
    },

    /** Close whichever dialog of this view is open. */
    onCloseDialog: function () {
      ["nameDialog", "repositoryDialog", "moveDialog", "userDialog", "passwordDialog", "shareDialog",
        "permissionDialog", "uploadDialog"].forEach(function (sId) {
        var oDialog = this.byId(sId);
        if (oDialog && oDialog.isOpen()) {
          oDialog.close();
        }
      }.bind(this));
    },

    /** Load a fragment once per view (cached by name). */
    loadFragment: function (sName) {
      this._mFragments = this._mFragments || {};
      if (!this._mFragments[sName]) {
        this._mFragments[sName] = Fragment.load({
          id: this.getView().getId(),
          name: "neko.services.documents.fragment." + sName,
          controller: this
        }).then(function (oControl) {
          this.getView().addDependent(oControl);
          oControl.addStyleClass(this.getOwnerComponent().getContentDensityClass());
          return oControl;
        }.bind(this));
      }
      return this._mFragments[sName];
    }
  });
});
