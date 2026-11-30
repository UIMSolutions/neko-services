sap.ui.define([
  "neko/documents/controller/BaseController"
], function (BaseController) {
  "use strict";

  return BaseController.extend("neko.services.documents.controller.App", {
    onInit: function () {
      this.getView().addStyleClass(this.getOwnerComponent().getContentDensityClass());
    }
  });
});
