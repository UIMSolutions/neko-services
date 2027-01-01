/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Entry point of configuration "gui", the earlier GtkD window. New work belongs into "desktop".
///
///   dub run --config=gui -- [<tenant>]
module gui;

import neko.services.auditlog;
import neko.services.auditlog.presentation.gui;

version (unittest) {
} else {
  int main(string[] argv) {
    auto config = loadConfig();
    auto tenant = argv.length > 1 ? argv[1] : config.defaultTenant;
    auto container = new Container(config);
    scope (exit)
      container.storage.close();
    return runAuditLogGui(container.ports, config, tenant, argv[0 .. 1]);
  }
}
