/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Cloud Portal service (SAP Build Work Zone / Fiori launchpad site manager style)
/// — hexagonal architecture:
///   domain ← ports ← application ← persistence / infrastructure ← presentation
module neko.services.portal;

public {
  import neko.services.service;

  import neko.services.portal.helpers;
  import neko.services.portal.domain;
  import neko.services.portal.ports;
  import neko.services.portal.application;
  import neko.services.portal.persistence;
  import neko.services.portal.infrastructure;
  import neko.services.portal.presentation;
}
