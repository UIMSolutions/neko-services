/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Presentation layer (driving adapters).
module neko.services.directory.presentation;

public {
  import neko.services.directory.presentation.resources;
  import neko.services.directory.presentation.tabular;
  import neko.services.directory.presentation.http;
  import neko.services.directory.presentation.odata;
  import neko.services.directory.presentation.scim;
  import neko.services.directory.presentation.cli;
  import neko.services.directory.presentation.web;
  // GtkD GUI: imported explicitly by source/gui.d (only built with --config=gui)
}
