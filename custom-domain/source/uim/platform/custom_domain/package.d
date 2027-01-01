/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// SAP BTP Custom Domain style service: custom domains, key pairs, server and
/// trusted certificates, TLS configurations, route mappings and DNS records —
/// multi-tenant, with users, roles, notifications and central search.
///
/// Layers (hexagonal / clean architecture):
///   domain → ports → application → persistence / infrastructure → presentation
module uim.platform.custom_domain;

public {
  import uim.platform.custom_domain.base;

  import uim.platform.custom_domain.domain;
  import uim.platform.custom_domain.ports;
  import uim.platform.custom_domain.application;
  import uim.platform.custom_domain.persistence;
  import uim.platform.custom_domain.infrastructure;
  import uim.platform.custom_domain.presentation;
  import uim.platform.custom_domain.support;
  import uim.platform.custom_domain.composition;
}
