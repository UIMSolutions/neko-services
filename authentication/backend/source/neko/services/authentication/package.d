/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Identity Authentication service (SAP Cloud Identity Services – Authentication style).
///
/// Hexagonal layout:
///   domain → ports → application → persistence / infrastructure → presentation
module neko.services.authentication;

public:
  import uim.oop;
  import neko.service;

  import neko.services.authentication.domain;
  import neko.services.authentication.ports;
  import neko.services.authentication.application;
  import neko.services.authentication.persistence;
  import neko.services.authentication.infrastructure;
  import neko.services.authentication.presentation;

