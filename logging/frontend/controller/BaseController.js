sap.ui.define([
  "sap/ui/core/mvc/Controller",
  "sap/ui/core/UIComponent",
  "sap/ui/core/Fragment",
  "sap/m/MessageBox",
  "neko/logging/model/formatter"
], function (Controller, UIComponent, Fragment, MessageBox, formatter) {
  "use strict";

  return Controller.extend("neko.services.logging.controller.BaseController", {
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

    /** @returns {neko.services.logging.model.session} */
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

    /** Load a fragment once per view (cached by name). */
    loadFragment: function (sName) {
      this._mFragments = this._mFragments || {};
      if (!this._mFragments[sName]) {
        this._mFragments[sName] = Fragment.load({
          id: this.getView().getId(),
          name: "neko.services.logging.fragment." + sName,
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
