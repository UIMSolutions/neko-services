/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.presentation.rest.client;

import vibe.http.client : HTTPClientRequest;
import vibe.web.rest : RestInterfaceClient;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;
import neko.services.auditlog.infrastructure.configuration;
import neko.services.auditlog.presentation.rest.interfaces;

@safe:

/// Typed client of a running server or service.
/// ---
/// auto client = new AuditLogClient("https://audit.example.com");
/// client.login("acme", "jane", password);
/// foreach (entry; client.api.listLogs().items) ...
/// ---
/// Failed calls throw vibe's RestException with the status and the service's message.
class AuditLogClient {
  private RestInterfaceClient!IAuditLogApi rest;
  string token; /// session token or JWT; set it directly to reuse one
  string language = "en"; /// language of error messages

  this(string baseUrl, string token = "") {
    this.token = token;
    rest = new RestInterfaceClient!IAuditLogApi(baseUrl.stripRight("/") ~ "/");
    rest.requestFilter = (HTTPClientRequest req) @safe {
      if (this.token.length)
        req.headers["Authorization"] = "Bearer " ~ this.token;
      req.headers["Accept-Language"] = language;
    };
  }

  IAuditLogApi api() {
    return rest;
  }

  LoginReply login(string tenant, string userName, string password) {
    auto reply = rest.login(tenant, userName, password);
    token = reply.token;
    return reply;
  }

  void logout() {
    rest.logout();
    token = "";
  }
}
