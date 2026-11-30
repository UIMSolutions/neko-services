sap.ui.define([
  "neko/documents/controller/BaseController",
  "sap/m/MessageBox",
  "sap/m/MessageToast"
], function (BaseController, MessageBox, MessageToast) {
  "use strict";

  var MB = 1024 * 1024;

  return BaseController.extend("neko.services.documents.controller.Main", {
    onInit: function () {
      this.getRouter().getRoute("main").attachPatternMatched(this._onMatched, this);
    },

    _ui: function () {
      return this.getModel("ui");
    },

    _onMatched: function (oEvent) {
      if (!this.getSession().isAuthenticated()) {
        return; // the component guard redirects to the login
      }
      var sTab = (oEvent.getParameter("arguments") || {}).tab || this._ui().getProperty("/selectedTab") || "overview";
      this._ui().setProperty("/selectedTab", sTab);
      if (!this._bLimits) {
        this._bLimits = true;
        this.api("/meta/limits").then(function (oLimits) {
          this._ui().setProperty("/limits", oLimits);
        }.bind(this)).catch(function () { /* defaults */ });
      }
      this._loadTab(sTab);
    },

    onTabSelect: function (oEvent) {
      this.getRouter().navTo("main", { tab: oEvent.getParameter("key") }, true);
    },

    _showTab: function (sTab) {
      this.getRouter().navTo("main", { tab: sTab }, true);
    },

    _loadTab: function (sTab) {
      switch (sTab) {
        case "browse": return this.loadRepositories().then(this.loadBrowse.bind(this));
        case "search": return this.onSearch();
        case "favorites": return this.loadFavorites();
        case "shares": return this.loadShares();
        case "repositories": return this.loadRepositories();
        case "users": return this.loadUsers();
        default: return this.loadDashboard();
      }
    },

    // ── Overview ───────────────────────────────────────────────────────────

    loadDashboard: function () {
      return this.api("/dashboard").then(function (oData) {
        this._ui().setProperty("/dashboard", oData);
      }.bind(this)).catch(this.showError.bind(this));
    },

    onTileBrowse: function () { this._showTab("browse"); },
    onTileRepositories: function () { this._showTab("repositories"); },
    onTileShares: function () { this._showTab("shares"); },

    onTileCheckedOut: function () {
      this._ui().setProperty("/search", { text: "", status: "checkedOut", mine: false, results: [], count: 0 });
      this._showTab("search");
    },

    // ── Browse ─────────────────────────────────────────────────────────────

    loadRepositories: function () {
      return this.api("/repositories").then(function (oData) {
        var oUi = this._ui();
        oUi.setProperty("/repositories", oData.value);
        var sCurrent = oUi.getProperty("/browse/repositoryId");
        var bKnown = oData.value.some(function (r) { return r.id === sCurrent; });
        if (!bKnown) {
          oUi.setProperty("/browse/repositoryId", oData.value.length ? oData.value[0].id : "");
          oUi.setProperty("/browse/folderId", "");
        }
      }.bind(this)).catch(this.showError.bind(this));
    },

    loadBrowse: function () {
      var oUi = this._ui();
      var sRepo = oUi.getProperty("/browse/repositoryId");
      if (!sRepo) {
        oUi.setProperty("/browse/items", []);
        return Promise.resolve();
      }
      var sFolder = oUi.getProperty("/browse/folderId");
      oUi.setProperty("/busy", true);
      return this.api("/browse?repositoryId=" + this.q(sRepo) + "&folderId=" + this.q(sFolder)).then(function (oData) {
        var aItems = oData.folders.map(function (f) {
          return Object.assign({ kind: "folder", status: "", versionLabel: "", fileSize: 0 }, f);
        }).concat(oData.documents.map(function (d) {
          return Object.assign({ kind: "document" }, d);
        }));
        var aCrumbs = [{ id: "", name: oData.repository.name }].concat(oData.breadcrumbs);
        var bWritableRepo = oData.repository.status === "active";
        oUi.setProperty("/browse", Object.assign(oUi.getProperty("/browse"), {
          repository: oData.repository,
          folder: oData.folder.id ? oData.folder : {},
          crumbs: oData.folder.id ? aCrumbs : [],
          items: aItems,
          myPermission: oData.myPermission,
          canWrite: bWritableRepo && this.formatter.canWrite(oData.myPermission),
          canAdmin: bWritableRepo && this.formatter.canAdmin(oData.myPermission)
        }));
      }.bind(this)).catch(function (oError) {
        if (oError.status === 404 && sFolder) {
          // folder vanished (deleted elsewhere): back to the repository root
          oUi.setProperty("/browse/folderId", "");
          return this.loadBrowse();
        }
        this.showError(oError);
      }.bind(this)).finally(function () {
        oUi.setProperty("/busy", false);
      });
    },

    /** Show `folderId` ("" = root) of `repositoryId` in the browse tab. */
    browseTo: function (sRepositoryId, sFolderId) {
      this._ui().setProperty("/browse/repositoryId", sRepositoryId);
      this._ui().setProperty("/browse/folderId", sFolderId || "");
      if (this._ui().getProperty("/selectedTab") === "browse") {
        this.loadBrowse();
      } else {
        this._showTab("browse");
      }
    },

    onRepositoryChange: function () {
      this._ui().setProperty("/browse/folderId", "");
      this.loadBrowse();
    },

    onCrumbPress: function (oEvent) {
      var oCrumb = oEvent.getSource().getBindingContext("ui").getObject();
      this._ui().setProperty("/browse/folderId", oCrumb.id);
      this.loadBrowse();
    },

    onBrowseItemPress: function (oEvent) {
      var oItem = oEvent.getSource().getBindingContext("ui").getObject();
      if (oItem.kind === "folder") {
        this._ui().setProperty("/browse/folderId", oItem.id);
        this.loadBrowse();
      } else {
        this.getRouter().navTo("document", { id: oItem.id });
      }
    },

    onFavoriteFolder: function () {
      var oBrowse = this._ui().getProperty("/browse");
      var oBody = oBrowse.folderId
        ? { resourceType: "folder", resourceId: oBrowse.folderId }
        : { resourceType: "repository", resourceId: oBrowse.repositoryId };
      this.api("/favorites", { method: "POST", body: oBody }).then(function () {
        MessageToast.show(this.getText("favoriteAdded"));
      }.bind(this)).catch(this.showError.bind(this));
    },

    // ── folders & links (name dialog) ──────────────────────────────────────

    _openNameDialog: function (sMode, sTitle, oDraft) {
      this._ui().setProperty("/dialog", { title: sTitle, mode: sMode, id: oDraft.id || "", error: "" });
      this._ui().setProperty("/folderDraft", oDraft);
      this.loadFragment("NameDialog").then(function (oDialog) { oDialog.open(); });
    },

    onCreateFolder: function () {
      this._openNameDialog("folder", this.getText("newFolder"), { name: "", description: "", linkUrl: "" });
    },

    onCreateLink: function () {
      this._openNameDialog("link", this.getText("newLink"), { name: "", description: "", linkUrl: "https://" });
    },

    onRenameFolder: function (oEvent) {
      var oItem = oEvent.getSource().getBindingContext("ui").getObject();
      this._openNameDialog("rename", this.getText("rename"), { id: oItem.id, name: oItem.name, description: oItem.description, linkUrl: "" });
    },

    onSaveName: function () {
      var oUi = this._ui();
      var oDialog = oUi.getProperty("/dialog");
      var oDraft = oUi.getProperty("/folderDraft");
      var oBrowse = oUi.getProperty("/browse");
      var p;
      if (oDialog.mode === "rename") {
        p = this.api("/folders/" + this.q(oDialog.id), { method: "PATCH", body: { name: oDraft.name, description: oDraft.description } });
      } else if (oDialog.mode === "link") {
        p = this.api("/documents", {
          method: "POST",
          body: {
            repositoryId: oBrowse.repositoryId, folderId: oBrowse.folderId, name: oDraft.name,
            description: oDraft.description, contentCategory: "link", linkUrl: oDraft.linkUrl
          }
        });
      } else {
        p = this.api("/folders", {
          method: "POST",
          body: { repositoryId: oBrowse.repositoryId, parentFolderId: oBrowse.folderId, name: oDraft.name, description: oDraft.description }
        });
      }
      p.then(function () {
        this.onCloseDialog();
        MessageToast.show(this.getText("saved"));
        this.loadBrowse();
      }.bind(this)).catch(function (oError) {
        oUi.setProperty("/dialog/error", this.errorText(oError));
      }.bind(this));
    },

    // ── upload / download / move / delete ──────────────────────────────────

    onUploadFiles: function (oEvent) {
      var oUploader = oEvent.getSource();
      var aFiles = Array.prototype.slice.call(oEvent.getParameter("files") || []);
      var oBrowse = this._ui().getProperty("/browse");
      var iMax = this._ui().getProperty("/limits/maxUploadBytes") || 0;
      var iRepoMax = oBrowse.repository.maxFileSize || 0;
      var iLimit = iRepoMax > 0 && (iMax === 0 || iRepoMax < iMax) ? iRepoMax : iMax;
      var aErrors = [];
      var iDone = 0;

      var pChain = aFiles.reduce(function (p, oFile) {
        return p.then(function () {
          if (iLimit > 0 && oFile.size > iLimit) {
            aErrors.push(oFile.name + ": " + this.getText("fileTooLarge", [this.formatter.bytes(iLimit)]));
            return null;
          }
          var sPath = "/documents/upload?repositoryId=" + this.q(oBrowse.repositoryId) + "&folderId=" + this.q(oBrowse.folderId)
            + "&fileName=" + this.q(oFile.name);
          return this.getSession().upload(sPath, oFile).then(function () {
            iDone++;
          }).catch(function (oError) {
            aErrors.push(oFile.name + ": " + this.errorText(oError));
          }.bind(this));
        }.bind(this));
      }.bind(this), Promise.resolve());

      this._ui().setProperty("/busy", true);
      pChain.finally(function () {
        this._ui().setProperty("/busy", false);
        oUploader.clear();
        if (iDone > 0) {
          MessageToast.show(this.getText("uploaded", [iDone]));
        }
        if (aErrors.length) {
          MessageBox.error(this.getText("uploadFailed"), { details: aErrors.join("\n") });
        }
        this.loadBrowse();
      }.bind(this));
    },

    onDownloadRow: function (oEvent) {
      var oItem = oEvent.getSource().getBindingContext("ui").getObject();
      this.getSession().download("/documents/" + this.q(oItem.id) + "/content", oItem.name).catch(this.showError.bind(this));
    },

    onMoveRow: function (oEvent) {
      var oItem = oEvent.getSource().getBindingContext("ui").getObject();
      this.openMoveDialog({
        kind: oItem.kind, id: oItem.id, name: oItem.name, repositoryId: oItem.repositoryId,
        folderId: oItem.kind === "folder" ? oItem.parentFolderId : oItem.folderId
      }, this.loadBrowse.bind(this));
    },

    onDeleteRow: function (oEvent) {
      var oItem = oEvent.getSource().getBindingContext("ui").getObject();
      var bFolder = oItem.kind === "folder";
      MessageBox.confirm(this.getText(bFolder ? "confirmDeleteFolder" : "confirmDelete", [oItem.name]), {
        emphasizedAction: MessageBox.Action.OK,
        onClose: function (sAction) {
          if (sAction !== MessageBox.Action.OK) {
            return;
          }
          var sPath = bFolder ? "/folders/" + this.q(oItem.id) + "?recursive=true" : "/documents/" + this.q(oItem.id);
          this.api(sPath, { method: "DELETE" }).then(function () {
            MessageToast.show(this.getText("deleted", [oItem.name]));
            this.loadBrowse();
          }.bind(this)).catch(this.showError.bind(this));
        }.bind(this)
      });
    },

    // ── Search ─────────────────────────────────────────────────────────────

    onShellSearch: function () {
      this._showTab("search");
      setTimeout(function () { this.byId("searchField").focus(); }.bind(this), 300);
    },

    onSearch: function () {
      var oSearch = this._ui().getProperty("/search");
      var sQuery = "/documents?top=200&orderBy=-updatedAt&q=" + this.q(oSearch.text) + "&status=" + this.q(oSearch.status)
        + (oSearch.mine ? "&checkedOutBy=me" : "");
      return this.api(sQuery).then(function (oData) {
        this._ui().setProperty("/search/results", oData.value);
        this._ui().setProperty("/search/count", oData.count);
      }.bind(this)).catch(this.showError.bind(this));
    },

    // ── Favorites ──────────────────────────────────────────────────────────

    loadFavorites: function () {
      return this.api("/favorites").then(function (oData) {
        this._ui().setProperty("/favorites", oData.value);
      }.bind(this)).catch(this.showError.bind(this));
    },

    onOpenFavorite: function (oEvent) {
      var oFav = oEvent.getSource().getBindingContext("ui").getObject();
      if (oFav.resourceType === "document") {
        this.getRouter().navTo("document", { id: oFav.resourceId });
      } else {
        this.browseTo(oFav.repositoryId, oFav.resourceType === "folder" ? oFav.resourceId : "");
      }
    },

    onDeleteFavorite: function (oEvent) {
      var oFav = oEvent.getParameter("listItem").getBindingContext("ui").getObject();
      this.api("/favorites/" + this.q(oFav.id), { method: "DELETE" })
        .then(this.loadFavorites.bind(this)).catch(this.showError.bind(this));
    },

    // ── Shares ─────────────────────────────────────────────────────────────

    loadShares: function () {
      return this.api("/shares").then(function (oData) {
        this._ui().setProperty("/shares", oData.value);
      }.bind(this)).catch(this.showError.bind(this));
    },

    onOpenShareDocument: function (oEvent) {
      this.getRouter().navTo("document", { id: oEvent.getSource().getBindingContext("ui").getProperty("documentId") });
    },

    onRevokeShare: function (oEvent) {
      var oShare = oEvent.getSource().getBindingContext("ui").getObject();
      this.api("/shares/" + this.q(oShare.id) + "/revoke", { method: "POST" })
        .then(this.loadShares.bind(this)).catch(this.showError.bind(this));
    },

    onDeleteShare: function (oEvent) {
      var oShare = oEvent.getSource().getBindingContext("ui").getObject();
      this.api("/shares/" + this.q(oShare.id), { method: "DELETE" })
        .then(this.loadShares.bind(this)).catch(this.showError.bind(this));
    },

    // ── Repositories ───────────────────────────────────────────────────────

    onOpenRepository: function (oEvent) {
      this.browseTo(oEvent.getSource().getBindingContext("ui").getProperty("id"), "");
    },

    onCreateRepository: function () {
      this._openRepositoryDialog("", { name: "", description: "", maxFileSize: 100, allowedFileTypes: "" });
    },

    onEditRepository: function (oEvent) {
      var oRepo = oEvent.getSource().getBindingContext("ui").getObject();
      this._openRepositoryDialog(oRepo.id, {
        name: oRepo.name, description: oRepo.description,
        maxFileSize: Math.round(oRepo.maxFileSize / MB), allowedFileTypes: oRepo.allowedFileTypes.join(", ")
      });
    },

    _openRepositoryDialog: function (sId, oDraft) {
      this._ui().setProperty("/dialog", {
        title: this.getText(sId ? "repositoryEdit" : "repositoryCreate"), mode: sId ? "edit" : "create", id: sId, error: ""
      });
      this._ui().setProperty("/repositoryDraft", oDraft);
      this.loadFragment("RepositoryDialog").then(function (oDialog) { oDialog.open(); });
    },

    onSaveRepository: function () {
      var oUi = this._ui();
      var oDialog = oUi.getProperty("/dialog");
      var oDraft = oUi.getProperty("/repositoryDraft");
      var oBody = {
        name: oDraft.name, description: oDraft.description,
        maxFileSize: Math.round(Number(oDraft.maxFileSize) * MB),
        allowedFileTypes: this.formatter.parseList(oDraft.allowedFileTypes)
      };
      var p = oDialog.id
        ? this.api("/repositories/" + this.q(oDialog.id), { method: "PATCH", body: oBody })
        : this.api("/repositories", { method: "POST", body: oBody });
      p.then(function () {
        this.onCloseDialog();
        MessageToast.show(this.getText("saved"));
        this.loadRepositories();
      }.bind(this)).catch(function (oError) {
        oUi.setProperty("/dialog/error", this.errorText(oError));
      }.bind(this));
    },

    onRepositoryStatus: function (oEvent) {
      var oButton = oEvent.getSource();
      var oRepo = oButton.getBindingContext("ui").getObject();
      this.api("/repositories/" + this.q(oRepo.id) + "/" + oButton.data("action"), { method: "POST" })
        .then(this.loadRepositories.bind(this)).catch(this.showError.bind(this));
    },

    onDeleteRepository: function (oEvent) {
      var oRepo = oEvent.getSource().getBindingContext("ui").getObject();
      MessageBox.warning(this.getText("confirmDeleteRepository", [oRepo.name, oRepo.documentCount]), {
        actions: [MessageBox.Action.DELETE, MessageBox.Action.CANCEL],
        emphasizedAction: MessageBox.Action.CANCEL,
        onClose: function (sAction) {
          if (sAction === MessageBox.Action.DELETE) {
            this.api("/repositories/" + this.q(oRepo.id) + "?force=true", { method: "DELETE" })
              .then(this.loadRepositories.bind(this)).catch(this.showError.bind(this));
          }
        }.bind(this)
      });
    },

    // ── Users (admin) ──────────────────────────────────────────────────────

    loadUsers: function () {
      if (!this.getSession().getModel().getProperty("/canAdmin")) {
        return Promise.resolve();
      }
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
      this.api("/users/" + this.q(oUser.id), { method: "PATCH", body: oChanges })
        .then(this.loadUsers.bind(this)).catch(this.showError.bind(this));
    },

    onDeleteUser: function (oEvent) {
      var oUser = oEvent.getSource().getBindingContext("ui").getObject();
      MessageBox.confirm(this.getText("confirmDelete", [oUser.userName]), {
        onClose: function (sAction) {
          if (sAction === MessageBox.Action.OK) {
            this.api("/users/" + this.q(oUser.id), { method: "DELETE" })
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
      this.getSession().logout(bEverywhere).then(function () {
        this.getRouter().navTo("login", {}, true);
      }.bind(this));
    }
  });
});
