/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Presentation layer (driving adapters).
module neko.services.objects.presentation;

public {
  import neko.services.objects.presentation.resources;
  import neko.services.objects.presentation.http;
  import neko.services.objects.presentation.odata;
  import neko.services.objects.presentation.cli;
  import neko.services.objects.presentation.web;
  import neko.services.objects.presentation.tabular;
  // GtkD GUI: imported explicitly by source/gui.d (only built with --config=gui)
}
