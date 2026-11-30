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

    /** Client-side view state (tab, browse location, REST data, dialog drafts). */
    createViewStateModel: function () {
      return new JSONModel({
        selectedTab: "overview",
        busy: false,
        limits: { maxUploadBytes: 0, linkSharesEnabled: true, maxLinkShareDays: 30 },
        dashboard: {},
        repositories: [],
        browse: {
          repositoryId: "", folderId: "", repository: {}, folder: {}, breadcrumbs: [], items: [],
          canWrite: false, canAdmin: false
        },
        search: { text: "", status: "", results: [], count: 0 },
        favorites: [],
        shares: [],
        users: [],
        dialog: { title: "", mode: "", id: "", error: "" },
        folderDraft: { name: "", description: "" },
        repositoryDraft: { name: "", description: "", maxFileSize: 100, allowedFileTypes: "" },
        moveDraft: { kind: "", id: "", name: "", repositoryId: "", folderId: "", folders: [] },
        userDraft: { userName: "", displayName: "", email: "", password: "", roles: ["viewer"] },
        passwordDraft: { current: "", next: "", repeat: "" }
      });
    }
  };
});
