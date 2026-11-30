sap.ui.define([
  "neko/logging/controller/BaseController"
], function (BaseController) {
  "use strict";

  return BaseController.extend("neko.services.logging.controller.App", {
    onInit: function () {
      this.getView().addStyleClass(this.getOwnerComponent().getContentDensityClass());
    }
  });
});
