/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Presentation layer (driving adapters).
module neko.services.portal.presentation;

public {
  import neko.services.portal.presentation.resources;
  import neko.services.portal.presentation.tabular;
  import neko.services.portal.presentation.http;
  import neko.services.portal.presentation.odata;
  import neko.services.portal.presentation.cli;
  import neko.services.portal.presentation.web;
  // GtkD GUI: imported explicitly by source/gui.d (only built with --config=gui)
}
