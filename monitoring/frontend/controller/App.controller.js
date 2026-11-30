sap.ui.define([
  "neko/monitoring/controller/BaseController"
], function (BaseController) {
  "use strict";

  return BaseController.extend("neko.monitoring.controller.App", {
    onInit: function () {
      this.getView().addStyleClass(this.getOwnerComponent().getContentDensityClass());
    }
  });
});
