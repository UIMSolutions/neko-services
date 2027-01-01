/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Custom Domain as a part of another program: the use cases without HTTP, then a service with a typed client.
///   cd examples/embedded && dub run
module app;

import std.stdio : writeln;
import uim.platform.custom_domain;
import vibe.core.core : exitEventLoop, runEventLoop, runTask;
import vibe.data.json : Json;

void main() {
  // no file: everything comes from here and from CUSTOM_DOMAIN_* variables
  auto config = loadCustomDomainConfig([
      "mode": Json("service"), "storage": Json("memory"), "port": Json(0), "adminPassword": Json("only for this example")
    ], "");

  // 1. the use cases, without any server
  auto container = new CustomDomainContainer(config);
  auto tenant = TenantId("default");
  CustomDomainInput input;
  input.domainName = "shop.example.com";
  auto domain = container.ports.domains.create(createCommand(tenant, Caller.system("example"), "", input));
  writeln("use case: ", domain.domainName, " is ", cast(string) domain.status);

  // 2. the whole service inside of this process, called with the typed client
  auto host = new CustomDomainHost(config);
  host.start();
  runTask(() nothrow {
    try {
      auto client = new CustomDomainClient("http://127.0.0.1:" ~ host.port.to!string);
      client.login("admin", "only for this example");
      client.api.domains.create(Draft!CustomDomainInput().set!"domainName"("api.example.com"));
      foreach (d; client.api.domains.list().items)
        writeln("client: ", d.domainName, " is ", d.status);
      writeln("health: ", client.health.status);
      host.stop();
    } catch (Exception e)
      assert(false, e.msg);
    exitEventLoop();
  });
  runEventLoop();
}
