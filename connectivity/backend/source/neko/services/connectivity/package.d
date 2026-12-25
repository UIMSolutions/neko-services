/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// ABAP environment service — hexagonal architecture:
///   domain ← ports ← application ← persistence / infrastructure ← presentation
module neko.services.connectivity;

public:
  import neko.service;

  import neko.services.connectivity.helpers;
  import neko.services.connectivity.domain;
  import neko.services.connectivity.ports;
  import neko.services.connectivity.application;
  import neko.services.connectivity.persistence;
  import neko.services.connectivity.infrastructure;
  import neko.services.connectivity.presentation;
