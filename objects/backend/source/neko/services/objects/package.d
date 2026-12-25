/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Object Store service — hexagonal architecture:
///   domain ← ports ← application ← persistence / infrastructure ← presentation
module neko.services.objects;

public {
  import neko.service;

  import neko.services.objects.helpers;
  import neko.services.objects.domain;
  import neko.services.objects.ports;
  import neko.services.objects.application;
  import neko.services.objects.persistence;
  import neko.services.objects.infrastructure;
  import neko.services.objects.presentation;
}
