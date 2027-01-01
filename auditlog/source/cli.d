/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Entry point of configuration "cli": REST client of a running server or service.
module cli;

import neko.services.auditlog.presentation.cli;

int main(string[] argv) {
  return new AuditLogCli().run(argv[1 .. $]);
}
