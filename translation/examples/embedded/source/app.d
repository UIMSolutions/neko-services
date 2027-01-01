/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Translation Hub as a part of another program: the use cases without HTTP, then a service with a typed client.
///   cd examples/embedded && dub run
module app;

import std.stdio : writeln;
import uim.platform.translation;
import vibe.core.core : exitEventLoop, runEventLoop, runTask;
import vibe.data.json : Json;

void main() {
  // no file: everything comes from here and from TRANSLATION_* variables
  auto config = loadTranslationConfig([
      "mode": Json("service"), "storage": Json("memory"), "port": Json(0), "adminPassword": Json("only for this example")
    ], "");

  // 1. the use cases, without any server
  auto container = new TranslationContainer(config);
  auto tenant = TenantId("default");
  auto request = TranslateTextsRequest(tenant, Caller.system("example"), "en", "de", ["Save", "Cancel"]);
  foreach (t; container.ports.translate.translateTexts(request).translations)
    writeln("use case: ", t.sourceText, " → ", t.translatedText);

  // 2. the whole service inside of this process, called with the typed client
  auto host = new TranslationHost(config);
  host.start();
  runTask(() nothrow {
    try {
      auto client = new TranslationClient("http://127.0.0.1:" ~ host.port.to!string);
      client.login("admin", "only for this example");
      client.api.projects.create(Draft!ProjectInput().set!"name"("Webshop").set!"targetLanguages"(["de", "fr"]));
      foreach (p; client.api.projects.list().items)
        writeln("client: ", p.name, " is ", p.status);
      writeln("health: ", client.health.status);
      host.stop();
    } catch (Exception e)
      assert(false, e.msg);
    exitEventLoop();
  });
  runEventLoop();
}
