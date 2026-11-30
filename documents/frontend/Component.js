sap.ui.define([
  "sap/ui/core/UIComponent",
  "sap/ui/Device",
  "neko/documents/model/models",
  "neko/documents/model/session"
], function (UIComponent, Device, models, Session) {
  "use strict";

  return UIComponent.extend("neko.services.documents.Component", {
    metadata: {
      manifest: "json",
      interfaces: ["sap.ui.core.IAsyncContentCreation"]
    },

    init: function () {
      UIComponent.prototype.init.apply(this, arguments);
      this.setModel(models.createDeviceModel(), "device");
      this.setModel(models.createViewStateModel(), "ui");

      // JWT session (login / refresh / logout) shared by all controllers
      this._session = new Session({ apiRoot: "api/v1" });
      this.setModel(this._session.getModel(), "session");
      this._session.attachODataModel(this.getModel());
      this._session.onExpired(this._onSessionExpired.bind(this));

      var oRouter = this.getRouter();
      oRouter.attachBeforeRouteMatched(this._guard, this);
      this._session.restore().finally(function () {
        oRouter.initialize();
      });
    },

    /** @returns {neko.services.documents.model.session} */
    getSession: function () {
      return this._session;
    },

    /** Every route except "login" requires an authenticated session. */
    _guard: function (oEvent) {
      var sRoute = oEvent.getParameter("name");
      if (sRoute !== "login" && !this._session.isAuthenticated()) {
        this._sReturnHash = window.location.hash.replace(/^#\/?/, "");
        // navigate after the current routing cycle has finished
        setTimeout(function () { this.getRouter().navTo("login", {}, true); }.bind(this), 0);
      }
    },

    /** Hash to return to after a successful login. */
    takeReturnHash: function () {
      var sHash = this._sReturnHash || "";
      this._sReturnHash = "";
      return sHash === "login" ? "" : sHash;
    },

    _onSessionExpired: function () {
      this.getRouter().navTo("login", {}, true);
    },

    /** "sapUiSizeCompact" on desktop, "sapUiSizeCozy" on touch devices. */
    getContentDensityClass: function () {
      if (this._sDensity === undefined) {
        this._sDensity = Device.support.touch ? "sapUiSizeCozy" : "sapUiSizeCompact";
      }
      return this._sDensity;
    },

    destroy: function () {
      if (this._session) {
        this._session.destroy();
      }
      UIComponent.prototype.destroy.apply(this, arguments);
    }
  });
});
