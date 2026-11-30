/**
 * JWT session handling for the Document Management app.
 *
 *  - login(user, password, tenant)  POST {api}/auth/login  → access + refresh token
 *  - refresh()                      POST {api}/auth/refresh (single flight, token rotation)
 *  - logout()                       POST {api}/auth/logout  (revokes the refresh token)
 *  - fetchJson(path, options)       REST call with Bearer token, transparently
 *                                   refreshes once on HTTP 401
 *  - upload(path, file)             raw binary upload (Blob / File) as request body
 *  - download(path) / preview(path) binary download with the bearer token
 *                                   (Blob → object URL, file name from Content-Disposition)
 *  - SSO: behind the SAP approuter (XSUAA) the approuter adds the token itself;
 *         restore() detects this via GET {api}/auth/me without a local token.
 *
 * Tokens are kept in sessionStorage (per browser tab, cleared on close), never
 * in localStorage. The access token is also pushed into the OData v4 model as
 * Authorization header.
 */
sap.ui.define([
  "sap/ui/base/Object",
  "sap/ui/model/json/JSONModel"
], function (BaseObject, JSONModel) {
  "use strict";

  var STORAGE_KEY = "neko.services.documents.session";
  var REFRESH_LEAD_MS = 60 * 1000;

  function readStore() {
    try {
      return JSON.parse(window.sessionStorage.getItem(STORAGE_KEY) || "null");
    } catch (e) {
      return null;
    }
  }

  function writeStore(oValue) {
    try {
      if (oValue) {
        window.sessionStorage.setItem(STORAGE_KEY, JSON.stringify(oValue));
      } else {
        window.sessionStorage.removeItem(STORAGE_KEY);
      }
    } catch (e) {
      // storage blocked (private mode): session lives in memory only
    }
  }

  /** Decode the payload of a JWT (no verification — the server verifies). */
  function decodeJwt(sToken) {
    try {
      var sPart = sToken.split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
      while (sPart.length % 4) { sPart += "="; }
      return JSON.parse(decodeURIComponent(Array.prototype.map.call(window.atob(sPart), function (c) {
        return "%" + ("00" + c.charCodeAt(0).toString(16)).slice(-2);
      }).join("")));
    } catch (e) {
      return null;
    }
  }

  /** True if the token claims grant the scope (local name, e.g. "Write"; Admin implies all). */
  function hasScope(aScopes, sScope) {
    return (aScopes || []).some(function (s) {
      var sName = s.substring(s.lastIndexOf(".") + 1);
      return sName === sScope || sName === "Admin";
    });
  }

  var Session = BaseObject.extend("neko.services.documents.model.session", {
    constructor: function (mSettings) {
      BaseObject.call(this);
      this._sApi = (mSettings && mSettings.apiRoot) || "api/v1";
      this._fnFetch = (mSettings && mSettings.fetch) || window.fetch.bind(window);
      this._oTokens = null;
      this._oRefreshPromise = null;
      this._iTimer = null;
      this._aODataModels = [];
      this._aExpiredHandlers = [];
      this._oModel = new JSONModel(this._emptyState());
    },

    _emptyState: function () {
      return {
        authenticated: false, sso: false, user: null, displayName: "", initials: "",
        scopes: [], canRead: false, canWrite: false, canAdmin: false,
        authMode: "jwt", busy: false
      };
    },

    getModel: function () { return this._oModel; },
    isAuthenticated: function () { return this._oModel.getProperty("/authenticated"); },
    getAccessToken: function () { return this._oTokens && this._oTokens.accessToken; },

    /** Register an OData v4 model that should send the bearer token. */
    attachODataModel: function (oModel) {
      if (oModel && oModel.changeHttpHeaders) {
        this._aODataModels.push(oModel);
        this._applyHeaders();
      }
    },

    onExpired: function (fn) { this._aExpiredHandlers.push(fn); },

    /** Restore a session from sessionStorage, or detect approuter SSO. */
    restore: function () {
      var that = this;
      return this._request("GET", "/auth/config").then(function (oConfig) {
        that._oModel.setProperty("/authMode", oConfig.authMode);
        that._oModel.setProperty("/xsuaa", !!oConfig.xsuaa);
      }).catch(function () { /* backend unreachable – login view shows the error */ })
        .then(function () {
          var oStored = readStore();
          if (oStored && oStored.refreshToken) {
            that._oTokens = oStored;
            that._applyHeaders();
            return that._loadUser().catch(function () {
              return that.refresh().then(that._loadUser.bind(that));
            });
          }
          // no local tokens: approuter SSO (XSUAA) or authMode "none"
          return that._loadUser(true);
        }).catch(function () {
          that._clear(false);
        });
    },

    login: function (sUserName, sPassword, sTenant) {
      var that = this;
      this._oModel.setProperty("/busy", true);
      return this._request("POST", "/auth/login", { userName: sUserName, password: sPassword, tenantId: sTenant || "" })
        .then(function (oResponse) {
          that._storeTokens(oResponse);
          return that._loadUser();
        }).finally(function () {
          that._oModel.setProperty("/busy", false);
        });
    },

    /** Exchange the refresh token for a new token pair (only one request in flight). */
    refresh: function () {
      var that = this;
      if (!this._oTokens || !this._oTokens.refreshToken) {
        return Promise.reject(new Error("No refresh token"));
      }
      if (!this._oRefreshPromise) {
        this._oRefreshPromise = this._request("POST", "/auth/refresh", { refreshToken: this._oTokens.refreshToken })
          .then(function (oResponse) {
            that._storeTokens(oResponse);
            return oResponse;
          }, function (oError) {
            that._clear(true);
            throw oError;
          }).finally(function () {
            that._oRefreshPromise = null;
          });
      }
      return this._oRefreshPromise;
    },

    logout: function (bEverywhere) {
      var that = this;
      var sRefresh = this._oTokens && this._oTokens.refreshToken;
      var bSso = this._oModel.getProperty("/sso");
      return this._request("POST", "/auth/logout", { refreshToken: sRefresh || "", everywhere: !!bEverywhere })
        .catch(function () { /* ignore: tokens are dropped locally anyway */ })
        .then(function () {
          that._clear(false);
          if (bSso) {
            // end the approuter / XSUAA session as well
            window.location.href = "/do/logout";
          }
        });
    },

    changePassword: function (sCurrent, sNew) {
      return this.fetchJson("/auth/password", { method: "POST", body: { currentPassword: sCurrent, newPassword: sNew } });
    },

    /**
     * REST call relative to the API root with the bearer token.
     * @param {string} sPath e.g. "/documents?q=offer"
     * @param {{method?: string, body?: object, raw?: Blob, contentType?: string, blob?: boolean}} [mOptions]
     * @returns {Promise<object|null>} parsed JSON (null for 204), or {blob, fileName, versionLabel} with `blob`
     */
    fetchJson: function (sPath, mOptions) {
      var that = this;
      var sMethod = (mOptions && mOptions.method) || "GET";
      var oBody = mOptions && mOptions.body;
      var mRaw = mOptions && (mOptions.raw !== undefined || mOptions.blob)
        ? { raw: mOptions.raw, contentType: mOptions.contentType, blob: !!mOptions.blob } : null;
      return this._request(sMethod, sPath, oBody, true, false, mRaw).catch(function (oError) {
        if (oError.status === 401 && that._oTokens && that._oTokens.refreshToken) {
          return that.refresh().then(function () {
            return that._request(sMethod, sPath, oBody, true, false, mRaw);
          });
        }
        if (oError.status === 401) {
          that._clear(true);
        }
        throw oError;
      });
    },

    /**
     * Upload a file as raw request body.
     * @param {string} sPath e.g. "/documents/upload?repositoryId=…&fileName=…"
     * @param {Blob} oFile
     * @param {string} [sMethod="POST"]
     */
    upload: function (sPath, oFile, sMethod) {
      return this.fetchJson(sPath, {
        method: sMethod || "POST", raw: oFile, contentType: oFile.type || "application/octet-stream"
      });
    },

    /** Download binary content and save it under the server supplied file name. */
    download: function (sPath, sFallbackName) {
      return this.fetchJson(sPath, { blob: true }).then(function (oResult) {
        var sUrl = URL.createObjectURL(oResult.blob);
        var oLink = document.createElement("a");
        oLink.href = sUrl;
        oLink.download = oResult.fileName || sFallbackName || "download";
        document.body.appendChild(oLink);
        oLink.click();
        document.body.removeChild(oLink);
        setTimeout(function () { URL.revokeObjectURL(sUrl); }, 30000);
        return oResult;
      });
    },

    /** Open content (PDF, image, text) in a new browser tab. */
    preview: function (sPath) {
      var oWindow = window.open("", "_blank");
      return this.fetchJson(sPath, { blob: true }).then(function (oResult) {
        var sUrl = URL.createObjectURL(oResult.blob);
        if (oWindow) {
          oWindow.location.href = sUrl;
        }
        setTimeout(function () { URL.revokeObjectURL(sUrl); }, 120000);
        return oResult;
      }).catch(function (oError) {
        if (oWindow) {
          oWindow.close();
        }
        throw oError;
      });
    },

    /**
     * The SAP approuter protects modifying requests with a CSRF token
     * ("X-CSRF-Token: Fetch"). Without approuter no token is returned and the
     * header is simply omitted.
     */
    _csrfToken: function (bRenew) {
      if (bRenew) {
        this._oCsrfPromise = null;
      }
      if (!this._oCsrfPromise) {
        this._oCsrfPromise = this._fnFetch(this._sApi + "/health", {
          method: "GET", credentials: "same-origin", headers: { "X-CSRF-Token": "Fetch" }
        }).then(function (oResponse) {
          return (oResponse.headers && oResponse.headers.get("X-CSRF-Token")) || "";
        }).catch(function () {
          return "";
        });
      }
      return this._oCsrfPromise;
    },

    _request: function (sMethod, sPath, oBody, bAuth, bCsrfRetry, mRaw) {
      var that = this;
      if (sMethod !== "GET" && sMethod !== "HEAD") {
        return this._csrfToken(bCsrfRetry).then(function (sCsrf) {
          return that._send(sMethod, sPath, oBody, bAuth, sCsrf, mRaw);
        }).catch(function (oError) {
          if (oError.status === 403 && oError.csrfRequired && !bCsrfRetry) {
            return that._request(sMethod, sPath, oBody, bAuth, true, mRaw);
          }
          throw oError;
        });
      }
      return this._send(sMethod, sPath, oBody, bAuth, "", mRaw);
    },

    _send: function (sMethod, sPath, oBody, bAuth, sCsrf, mRaw) {
      var mHeaders = { "Accept": mRaw && mRaw.blob ? "*/*" : "application/json" };
      var vPayload;
      if (sCsrf && sCsrf !== "unsafe") {
        mHeaders["X-CSRF-Token"] = sCsrf;
      }
      if (mRaw && mRaw.raw !== undefined) {
        mHeaders["Content-Type"] = mRaw.contentType || "application/octet-stream";
        vPayload = mRaw.raw;
      } else if (oBody !== undefined) {
        mHeaders["Content-Type"] = "application/json";
        vPayload = JSON.stringify(oBody);
      }
      if (bAuth && this.getAccessToken()) {
        mHeaders.Authorization = "Bearer " + this.getAccessToken();
      }
      return this._fnFetch(this._sApi + sPath, {
        method: sMethod,
        headers: mHeaders,
        credentials: "same-origin",
        body: vPayload
      }).then(function (oResponse) {
        if (oResponse.status === 204) {
          return null;
        }
        if (mRaw && mRaw.blob && oResponse.ok) {
          return oResponse.blob().then(function (oBlob) {
            return {
              blob: oBlob,
              fileName: Session.fileNameOf(oResponse.headers.get("Content-Disposition")),
              versionLabel: oResponse.headers.get("X-Version-Label") || ""
            };
          });
        }
        return oResponse.text().then(function (sText) {
          var oData = null;
          try { oData = sText ? JSON.parse(sText) : null; } catch (e) { oData = { error: { message: sText } }; }
          if (!oResponse.ok) {
            var oError = new Error((oData && oData.error && oData.error.message) || oResponse.statusText);
            oError.status = oResponse.status;
            oError.csrfRequired = oResponse.status === 403 && !!oResponse.headers
              && /required/i.test(oResponse.headers.get("X-CSRF-Token") || "");
            oError.details = oData && oData.error && oData.error.details;
            throw oError;
          }
          return oData;
        });
      });
    },

    _loadUser: function (bSso) {
      var that = this;
      return this._request("GET", "/auth/me", undefined, true).then(function (oUser) {
        var aScopes = oUser.scopes || [];
        var sName = oUser.displayName || oUser.userName || "";
        that._oModel.setData(Object.assign(that._emptyState(), {
          authenticated: true,
          sso: !!bSso && oUser.authMethod !== "development",
          authMode: that._oModel.getProperty("/authMode"),
          xsuaa: that._oModel.getProperty("/xsuaa"),
          user: oUser,
          displayName: sName,
          initials: sName.split(/\s+/).map(function (s) { return s.charAt(0); }).join("").substring(0, 2).toUpperCase(),
          scopes: aScopes,
          canRead: hasScope(aScopes, "Read"),
          canWrite: hasScope(aScopes, "Write"),
          canAdmin: hasScope(aScopes, "Admin")
        }));
        return oUser;
      });
    },

    _storeTokens: function (oResponse) {
      var oClaims = decodeJwt(oResponse.access_token) || {};
      this._oTokens = {
        accessToken: oResponse.access_token,
        refreshToken: oResponse.refresh_token,
        expiresAt: oClaims.exp ? oClaims.exp * 1000 : Date.now() + oResponse.expires_in * 1000
      };
      writeStore(this._oTokens);
      this._applyHeaders();
      this._scheduleRefresh();
    },

    /** Refresh shortly before the access token expires. */
    _scheduleRefresh: function () {
      clearTimeout(this._iTimer);
      if (!this._oTokens) {
        return;
      }
      var iDelay = Math.max(5000, this._oTokens.expiresAt - Date.now() - REFRESH_LEAD_MS);
      this._iTimer = setTimeout(function () {
        this.refresh().catch(function () { /* handled in refresh() */ });
      }.bind(this), iDelay);
    },

    _applyHeaders: function () {
      var sToken = this.getAccessToken();
      this._aODataModels.forEach(function (oModel) {
        try {
          // UI5 1.120 removes a header with `undefined` (null is rejected)
          oModel.changeHttpHeaders({ Authorization: sToken ? "Bearer " + sToken : undefined });
        } catch (e) {
          // pending changes in the model: the header is applied with the next call
        }
      });
    },

    _clear: function (bNotify) {
      clearTimeout(this._iTimer);
      var bWasAuthenticated = this.isAuthenticated();
      this._oTokens = null;
      writeStore(null);
      this._applyHeaders();
      var sMode = this._oModel.getProperty("/authMode");
      var bXsuaa = this._oModel.getProperty("/xsuaa");
      this._oModel.setData(Object.assign(this._emptyState(), { authMode: sMode, xsuaa: bXsuaa }));
      if (bNotify && bWasAuthenticated) {
        this._aExpiredHandlers.forEach(function (fn) { fn(); });
      }
    },

    destroy: function () {
      clearTimeout(this._iTimer);
      BaseObject.prototype.destroy.apply(this, arguments);
    }
  });

  /** File name from a Content-Disposition header (RFC 6266 / 5987). */
  Session.fileNameOf = function (sHeader) {
    if (!sHeader) {
      return "";
    }
    var aExt = /filename\*=UTF-8''([^;]+)/i.exec(sHeader);
    if (aExt) {
      try { return decodeURIComponent(aExt[1].trim()); } catch (e) { /* fall through */ }
    }
    var aPlain = /filename="?([^";]+)"?/i.exec(sHeader);
    return aPlain ? aPlain[1] : "";
  };

  // exposed for unit tests
  Session.decodeJwt = decodeJwt;
  Session.hasScope = hasScope;
  return Session;
});
