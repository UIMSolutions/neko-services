sap.ui.define([
  "neko/documents/controller/BaseController",
  "sap/ui/model/json/JSONModel"
], function (BaseController, JSONModel) {
  "use strict";

  return BaseController.extend("neko.services.documents.controller.Login", {
    onInit: function () {
      this.getView().setModel(new JSONModel({ userName: "", password: "", tenantId: "" }), "login");
      this.getRouter().getRoute("login").attachPatternMatched(this._onMatched, this);
    },

    _onMatched: function () {
      if (this.getSession().isAuthenticated()) {
        this._continue();
        return;
      }
      this.byId("loginError").setVisible(false);
      this.getModel("login").setProperty("/password", "");
      setTimeout(function () { this.byId("userInput").focus(); }.bind(this), 300);
    },

    onLogin: function () {
      var oData = this.getModel("login").getData();
      var oStrip = this.byId("loginError");
      if (!oData.userName || !oData.password) {
        oStrip.setText(this.getText("loginMissing")).setVisible(true);
        return;
      }
      oStrip.setVisible(false);
      this.getSession().login(oData.userName.trim(), oData.password, oData.tenantId.trim())
        .then(function () {
          this.getModel("login").setProperty("/password", "");
          this._continue();
        }.bind(this))
        .catch(function (oError) {
          var sText = oError.status === 429 ? this.getText("loginThrottled")
            : (oError.status ? oError.message : this.getText("loginUnreachable"));
          oStrip.setText(sText).setVisible(true);
          this.getModel("login").setProperty("/password", "");
          this.byId("passwordInput").focus();
        }.bind(this));
    },

    /** Go back to where the user wanted to go before the login. */
    _continue: function () {
      var sHash = this.getOwnerComponent().takeReturnHash();
      var oRouter = this.getRouter();
      if (sHash) {
        oRouter.getHashChanger().replaceHash(sHash);
      } else {
        oRouter.navTo("main", {}, true);
      }
    }
  });
});
