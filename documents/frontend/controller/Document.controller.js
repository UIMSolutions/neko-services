sap.ui.define([
  "neko/documents/controller/BaseController",
  "sap/ui/model/json/JSONModel",
  "sap/ui/core/routing/History",
  "sap/m/MessageBox",
  "sap/m/MessageToast"
], function (BaseController, JSONModel, History, MessageBox, MessageToast) {
  "use strict";

  /** Object page of one document: metadata, versions, check-out / in, shares, permissions. */
  return BaseController.extend("neko.services.documents.controller.Document", {
    onInit: function () {
      this.getView().setModel(new JSONModel(this._emptyState()), "doc");
      this.getRouter().getRoute("document").attachPatternMatched(this._onMatched, this);
    },

    _emptyState: function () {
      return {
        busy: false, editing: false, error: "", document: {}, draft: {}, crumbs: [], versions: [],
        shares: [], permissions: [], propertiesText: "",
        canWrite: false, canEdit: false, canUpload: false, canAdmin: false, canDelete: false,
        canCheckOut: false, canCancelCheckOut: false
      };
    },

    _doc: function () {
      return this.getModel("doc");
    },

    _id: function () {
      return this._doc().getProperty("/document/id");
    },

    _onMatched: function (oEvent) {
      if (!this.getSession().isAuthenticated()) {
        return;
      }
      this._doc().setData(this._emptyState());
      this._sId = oEvent.getParameter("arguments").id;
      this.reload();
    },

    /** Load document, breadcrumbs, versions and (for admins) shares and permissions. */
    reload: function () {
      var oDoc = this._doc();
      oDoc.setProperty("/busy", true);
      return this.api("/documents/" + this.q(this._sId)).then(function (oDocument) {
        this._setDocument(oDocument);
        var aLoads = [this._loadCrumbs(oDocument)];
        if (oDocument.contentCategory === "file") {
          aLoads.push(this._loadVersions());
        }
        if (this.formatter.canAdmin(oDocument.myPermission)) {
          aLoads.push(this._loadShares(), this._loadPermissions());
        }
        return Promise.all(aLoads);
      }.bind(this)).catch(function (oError) {
        if (oError.status === 404) {
          MessageBox.error(this.getText("documentGone"), { onClose: this.onNavBack.bind(this) });
          return;
        }
        this.showError(oError);
      }.bind(this)).finally(function () {
        oDoc.setProperty("/busy", false);
      });
    },

    _setDocument: function (d) {
      var oDoc = this._doc();
      var bFile = d.contentCategory === "file";
      var bWrite = this.formatter.canWrite(d.myPermission);
      var bAdmin = this.formatter.canAdmin(d.myPermission);
      var bLockedByOther = !!d.checkedOutBy && !d.checkedOutByMe;
      var bArchived = d.status === "archived";
      oDoc.setProperty("/document", d);
      oDoc.setProperty("/canWrite", bWrite);
      oDoc.setProperty("/canAdmin", bAdmin);
      oDoc.setProperty("/canEdit", bWrite && !bLockedByOther && !bArchived);
      oDoc.setProperty("/canUpload", bFile && bWrite && !bLockedByOther && !bArchived);
      oDoc.setProperty("/canCheckOut", bFile && bWrite && !d.checkedOutBy && !bArchived);
      oDoc.setProperty("/canCancelCheckOut", !!d.checkedOutBy && (d.checkedOutByMe || bAdmin));
      oDoc.setProperty("/canDelete", bAdmin && !bLockedByOther);
      oDoc.setProperty("/propertiesText", Object.keys(d.properties || {}).map(function (k) {
        return k + " = " + d.properties[k];
      }).join("\n"));
    },

    _loadCrumbs: function (d) {
      return this.api("/browse?repositoryId=" + this.q(d.repositoryId) + "&folderId=" + this.q(d.folderId)).then(function (oData) {
        var aCrumbs = [{ id: "", name: oData.repository.name, repositoryId: d.repositoryId }]
          .concat(oData.breadcrumbs, oData.folder.id ? [oData.folder] : [])
          .map(function (c) { return Object.assign({ repositoryId: d.repositoryId }, c); });
        this._doc().setProperty("/crumbs", aCrumbs);
      }.bind(this)).catch(function () {
        this._doc().setProperty("/crumbs", []);
      }.bind(this));
    },

    _loadVersions: function () {
      return this.api("/documents/" + this.q(this._sId) + "/versions").then(function (oData) {
        this._doc().setProperty("/versions", oData.value);
      }.bind(this));
    },

    _loadShares: function () {
      return this.api("/shares?documentId=" + this.q(this._sId)).then(function (oData) {
        this._doc().setProperty("/shares", oData.value);
      }.bind(this)).catch(function () {
        this._doc().setProperty("/shares", []);
      }.bind(this));
    },

    /** Grants on the document and on everything it inherits from (folders, repository). */
    _loadPermissions: function () {
      var aTargets = this._permissionTargets();
      return Promise.all(aTargets.map(function (t) {
        return this.api("/permissions?resourceType=" + t.type + "&resourceId=" + this.q(t.id))
          .then(function (oData) { return oData.value; })
          .catch(function () { return []; });
      }.bind(this))).then(function (aLists) {
        this._doc().setProperty("/permissions", [].concat.apply([], aLists));
      }.bind(this));
    },

    _permissionTargets: function () {
      var d = this._doc().getProperty("/document");
      var aCrumbs = this._doc().getProperty("/crumbs");
      var aTargets = [{ type: "document", id: d.id, key: "document:" + d.id, text: this.getText("resourceType_document") + ": " + d.name }];
      aCrumbs.slice().reverse().forEach(function (c) {
        if (c.id) {
          aTargets.push({ type: "folder", id: c.id, key: "folder:" + c.id, text: this.getText("resourceType_folder") + ": " + (c.path || c.name) });
        }
      }.bind(this));
      aTargets.push({ type: "repository", id: d.repositoryId, key: "repository:" + d.repositoryId,
        text: this.getText("resourceType_repository") + ": " + (aCrumbs.length ? aCrumbs[0].name : d.repositoryId) });
      return aTargets;
    },

    // ── navigation ─────────────────────────────────────────────────────────

    onNavBack: function () {
      if (History.getInstance().getPreviousHash() !== undefined) {
        window.history.go(-1);
      } else {
        this.getRouter().navTo("main", { tab: "browse" }, true);
      }
    },

    onCrumbPress: function (oEvent) {
      var oCrumb = oEvent.getSource().getBindingContext("doc").getObject();
      var oUi = this.getModel("ui");
      oUi.setProperty("/browse/repositoryId", oCrumb.repositoryId);
      oUi.setProperty("/browse/folderId", oCrumb.id || "");
      this.getRouter().navTo("main", { tab: "browse" });
    },

    // ── content ────────────────────────────────────────────────────────────

    onDownload: function () {
      var d = this._doc().getProperty("/document");
      this.getSession().download("/documents/" + this.q(d.id) + "/content", d.name).catch(this.showError.bind(this));
    },

    onPreview: function () {
      this.getSession().preview("/documents/" + this.q(this._id()) + "/content?inline=true").catch(this.showError.bind(this));
    },

    onOpenLink: function () {
      var sUrl = this._doc().getProperty("/document/linkUrl");
      if (/^https?:\/\//.test(sUrl)) {
        window.open(sUrl, "_blank", "noopener,noreferrer");
      }
    },

    onDownloadVersion: function (oEvent) {
      var v = oEvent.getSource().getBindingContext("doc").getObject();
      this.getSession().download("/documents/" + this.q(this._id()) + "/versions/" + this.q(v.id) + "/content", v.fileName)
        .catch(this.showError.bind(this));
    },

    onRestoreVersion: function (oEvent) {
      var v = oEvent.getSource().getBindingContext("doc").getObject();
      MessageBox.confirm(this.getText("confirmRestore", [v.label]), {
        onClose: function (sAction) {
          if (sAction === MessageBox.Action.OK) {
            this.api("/documents/" + this.q(this._id()) + "/versions/" + this.q(v.id) + "/restore", { method: "POST", body: {} })
              .then(function () {
                MessageToast.show(this.getText("restored", [v.label]));
                this.reload();
              }.bind(this)).catch(this.showError.bind(this));
          }
        }.bind(this)
      });
    },

    // ── new version / check-in (upload dialog) ─────────────────────────────

    _openUpload: function (sMode) {
      var oUi = this.getModel("ui");
      oUi.setProperty("/dialog", { title: this.getText(sMode === "checkin" ? "checkIn" : "newVersion"), mode: sMode, id: this._id(), error: "" });
      oUi.setProperty("/uploadDraft", { comment: "", major: false });
      this._oVersionFile = null;
      this.loadFragment("UploadDialog").then(function (oDialog) {
        this.byId("versionUploader").clear();
        oDialog.open();
      }.bind(this));
    },

    onNewVersion: function () {
      this._openUpload("version");
    },

    onCheckIn: function () {
      this._openUpload("checkin");
    },

    onVersionFileChange: function (oEvent) {
      var aFiles = oEvent.getParameter("files");
      this._oVersionFile = aFiles && aFiles.length ? aFiles[0] : null;
    },

    onConfirmUpload: function () {
      var oUi = this.getModel("ui");
      var oDialog = oUi.getProperty("/dialog");
      var oDraft = oUi.getProperty("/uploadDraft");
      var oFile = this._oVersionFile;
      if (oDialog.mode === "version" && !oFile) {
        oUi.setProperty("/dialog/error", this.getText("chooseFile"));
        return;
      }
      var iMax = oUi.getProperty("/limits/maxUploadBytes") || 0;
      if (oFile && iMax > 0 && oFile.size > iMax) {
        oUi.setProperty("/dialog/error", this.getText("fileTooLarge", [this.formatter.bytes(iMax)]));
        return;
      }
      var sQuery = "?major=" + (oDraft.major ? "true" : "false") + "&comment=" + this.q(oDraft.comment)
        + (oFile ? "&fileName=" + this.q(oFile.name) : "");
      var sBase = "/documents/" + this.q(oDialog.id);
      var p;
      if (oDialog.mode === "checkin") {
        p = oFile ? this.getSession().upload(sBase + "/checkin" + sQuery, oFile)
          : this.api(sBase + "/checkin" + sQuery, { method: "POST" });
      } else {
        p = this.getSession().upload(sBase + "/content" + sQuery, oFile, "PUT");
      }
      oUi.setProperty("/busy", true);
      p.then(function (oDocument) {
        this.onCloseDialog();
        MessageToast.show(this.getText(oDialog.mode === "checkin" ? "checkedIn" : "versionUploaded", [oDocument.versionLabel]));
        this.reload();
      }.bind(this)).catch(function (oError) {
        oUi.setProperty("/dialog/error", this.errorText(oError));
      }.bind(this)).finally(function () {
        oUi.setProperty("/busy", false);
      });
    },

    // ── lock ───────────────────────────────────────────────────────────────

    onCheckOut: function () {
      this._post("/checkout", "checkedOut");
    },

    onCancelCheckOut: function () {
      this._post("/cancel-checkout", "checkOutCancelled");
    },

    onArchive: function () {
      this._post("/archive", "archived");
    },

    onUnarchive: function () {
      this._post("/unarchive", "unarchived");
    },

    _post: function (sAction, sToastKey) {
      this.api("/documents/" + this.q(this._id()) + sAction, { method: "POST" }).then(function (oDocument) {
        this._setDocument(oDocument);
        MessageToast.show(this.getText(sToastKey));
      }.bind(this)).catch(this.showError.bind(this));
    },

    // ── metadata ───────────────────────────────────────────────────────────

    onEdit: function () {
      var d = this._doc().getProperty("/document");
      this._doc().setProperty("/draft", {
        name: d.name, description: d.description, linkUrl: d.linkUrl, tags: (d.tags || []).join(", "),
        properties: Object.keys(d.properties || {}).map(function (k) { return k + "=" + d.properties[k]; }).join("\n")
      });
      this._doc().setProperty("/error", "");
      this._doc().setProperty("/editing", true);
    },

    onCancelEdit: function () {
      this._doc().setProperty("/editing", false);
      this._doc().setProperty("/error", "");
    },

    onSave: function () {
      var oDraft = this._doc().getProperty("/draft");
      var mProperties = {};
      String(oDraft.properties || "").split("\n").forEach(function (sLine) {
        var i = sLine.indexOf("=");
        if (i > 0) {
          mProperties[sLine.substring(0, i).trim()] = sLine.substring(i + 1).trim();
        }
      });
      var oBody = {
        name: oDraft.name, description: oDraft.description, tags: this.formatter.parseList(oDraft.tags), properties: mProperties
      };
      if (this._doc().getProperty("/document/contentCategory") !== "file") {
        oBody.linkUrl = oDraft.linkUrl;
      }
      this.api("/documents/" + this.q(this._id()), { method: "PATCH", body: oBody }).then(function (oDocument) {
        this._setDocument(oDocument);
        this._doc().setProperty("/editing", false);
        MessageToast.show(this.getText("saved"));
      }.bind(this)).catch(function (oError) {
        this._doc().setProperty("/error", this.errorText(oError));
      }.bind(this));
    },

    onToggleFavorite: function (oEvent) {
      var bPressed = oEvent.getParameter("pressed");
      var p;
      if (bPressed) {
        p = this.api("/favorites", { method: "POST", body: { resourceType: "document", resourceId: this._id() } });
      } else {
        p = this.api("/favorites").then(function (oData) {
          var oFav = oData.value.filter(function (f) { return f.resourceType === "document" && f.resourceId === this._id(); }.bind(this))[0];
          return oFav ? this.api("/favorites/" + this.q(oFav.id), { method: "DELETE" }) : null;
        }.bind(this));
      }
      p.then(function () {
        MessageToast.show(this.getText(bPressed ? "favoriteAdded" : "favoriteRemoved"));
      }.bind(this)).catch(function (oError) {
        this._doc().setProperty("/document/isFavorite", !bPressed);
        this.showError(oError);
      }.bind(this));
    },

    onMore: function (oEvent) {
      var oButton = oEvent.getSource();
      this.loadFragment("DocumentActions").then(function (oSheet) { oSheet.openBy(oButton); });
    },

    onMove: function () {
      var d = this._doc().getProperty("/document");
      this.openMoveDialog({ kind: "document", id: d.id, name: d.name, repositoryId: d.repositoryId, folderId: d.folderId },
        this.reload.bind(this));
    },

    onCopyId: function () {
      var sId = this._id();
      if (navigator.clipboard) {
        navigator.clipboard.writeText(sId).then(function () { MessageToast.show(this.getText("copied")); }.bind(this));
      }
    },

    onDelete: function () {
      var d = this._doc().getProperty("/document");
      MessageBox.warning(this.getText("confirmDeleteDocument", [d.name, d.versionCount]), {
        actions: [MessageBox.Action.DELETE, MessageBox.Action.CANCEL],
        emphasizedAction: MessageBox.Action.CANCEL,
        onClose: function (sAction) {
          if (sAction === MessageBox.Action.DELETE) {
            this.api("/documents/" + this.q(d.id), { method: "DELETE" }).then(function () {
              MessageToast.show(this.getText("deleted", [d.name]));
              this.getRouter().navTo("main", { tab: "browse" }, true);
            }.bind(this)).catch(this.showError.bind(this));
          }
        }.bind(this)
      });
    },

    // ── shares ─────────────────────────────────────────────────────────────

    onCreateShare: function () {
      var oUi = this.getModel("ui");
      oUi.setProperty("/dialog/error", "");
      oUi.setProperty("/shareDraft", { shareType: "internal", sharedWith: "", permissionLevel: "read", expires: null, note: "", link: "" });
      this.loadFragment("ShareDialog").then(function (oDialog) { oDialog.open(); });
    },

    onShareTypeChange: function () {
      var oUi = this.getModel("ui");
      if (oUi.getProperty("/shareDraft/shareType") !== "internal") {
        oUi.setProperty("/shareDraft/permissionLevel", "read");
      }
    },

    onSaveShare: function () {
      var oUi = this.getModel("ui");
      var oDraft = oUi.getProperty("/shareDraft");
      var oExpires = oDraft.expires;
      var oBody = {
        documentId: this._id(), shareType: oDraft.shareType,
        sharedWith: oDraft.shareType === "public" ? "" : oDraft.sharedWith,
        permissionLevel: oDraft.shareType === "internal" ? oDraft.permissionLevel : "read",
        // the chosen day counts completely
        expiresAt: oExpires ? new Date(oExpires.getFullYear(), oExpires.getMonth(), oExpires.getDate(), 23, 59, 59).getTime() : 0,
        note: oDraft.note
      };
      this.api("/shares", { method: "POST", body: oBody }).then(function (oShare) {
        this._loadShares();
        if (oShare.url) {
          oUi.setProperty("/shareDraft/link", window.location.origin + this._apiOrigin() + oShare.url);
        } else {
          this.onCloseDialog();
          MessageToast.show(this.getText("shared", [oShare.sharedWith]));
        }
      }.bind(this)).catch(function (oError) {
        oUi.setProperty("/dialog/error", this.errorText(oError));
      }.bind(this));
    },

    /** Path prefix of the app (the API is relative to the app root, e.g. behind the approuter). */
    _apiOrigin: function () {
      var sPath = window.location.pathname;
      return sPath.substring(0, sPath.lastIndexOf("/"));
    },

    onCopyShareLink: function () {
      var sLink = this.getModel("ui").getProperty("/shareDraft/link");
      if (navigator.clipboard) {
        navigator.clipboard.writeText(sLink).then(function () { MessageToast.show(this.getText("copied")); }.bind(this));
      }
    },

    onRevokeShare: function (oEvent) {
      var oShare = oEvent.getSource().getBindingContext("doc").getObject();
      this.api("/shares/" + this.q(oShare.id) + "/revoke", { method: "POST" })
        .then(this._loadShares.bind(this)).catch(this.showError.bind(this));
    },

    onDeleteShare: function (oEvent) {
      var oShare = oEvent.getSource().getBindingContext("doc").getObject();
      this.api("/shares/" + this.q(oShare.id), { method: "DELETE" })
        .then(this._loadShares.bind(this)).catch(this.showError.bind(this));
    },

    // ── permissions ────────────────────────────────────────────────────────

    onGrantPermission: function () {
      var oUi = this.getModel("ui");
      var aTargets = this._permissionTargets();
      oUi.setProperty("/dialog/error", "");
      oUi.setProperty("/permissionDraft", { target: aTargets[0].key, targets: aTargets, userName: "", level: "read" });
      if (this.getSession().getModel().getProperty("/canAdmin") && !oUi.getProperty("/users").length) {
        this.api("/users").then(function (oData) { oUi.setProperty("/users", oData.value); }).catch(function () { /* optional */ });
      }
      this.loadFragment("PermissionDialog").then(function (oDialog) { oDialog.open(); });
    },

    onSavePermission: function () {
      var oUi = this.getModel("ui");
      var oDraft = oUi.getProperty("/permissionDraft");
      var aKey = oDraft.target.split(":");
      this.api("/permissions", {
        method: "POST", body: { resourceType: aKey[0], resourceId: aKey.slice(1).join(":"), userName: oDraft.userName, level: oDraft.level }
      }).then(function () {
        this.onCloseDialog();
        MessageToast.show(this.getText("saved"));
        this._loadPermissions();
      }.bind(this)).catch(function (oError) {
        oUi.setProperty("/dialog/error", this.errorText(oError));
      }.bind(this));
    },

    onRevokePermission: function (oEvent) {
      var oPermission = oEvent.getSource().getBindingContext("doc").getObject();
      this.api("/permissions/" + this.q(oPermission.id), { method: "DELETE" })
        .then(this._loadPermissions.bind(this)).catch(this.showError.bind(this));
    }
  });
});
