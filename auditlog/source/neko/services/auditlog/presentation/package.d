/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Headless adapters only. web, cli, webview and gui are imported by the entry points that need them.
module neko.services.auditlog.presentation;

public {
  import neko.services.auditlog.presentation.rest;
  import neko.services.auditlog.presentation.odata;
  import neko.services.auditlog.presentation.http;
  import neko.services.auditlog.presentation.i18n;
}
