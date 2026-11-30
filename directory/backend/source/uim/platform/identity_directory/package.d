/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Identity Directory service — hexagonal architecture:
///   domain ← ports ← application ← persistence / infrastructure ← presentation
module neko.services.directory;

public {
  import neko.services.service;

  import neko.services.directory.helpers;
  import neko.services.directory.domain;
  import neko.services.directory.ports;
  import neko.services.directory.application;
  import neko.services.directory.persistence;
  import neko.services.directory.infrastructure;
  import neko.services.directory.presentation;
}
