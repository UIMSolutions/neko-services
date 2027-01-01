/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Entry point of configuration "server": web pages, REST and OData with login, tenants and roles.
module server;

import neko.services.auditlog;
import neko.services.auditlog.presentation.web;
import vibe.http.router : URLRouter;

int main() {
  return serve((AuditLogPorts ports, AuditLogConfig config) @safe {
    auto pages = new WebPages(ports, config, "server");
    return (URLRouter router) @safe { pages.registerRoutes(router); };
  });
}
