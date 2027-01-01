/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Ports: driving (use cases, services) and driven (repositories, gateways).
/// The low-level storage port is IDocumentStore of uim.service (uim-framework).
module uim.platform.custom_domain.ports;

public {
  import uim.platform.custom_domain.ports.driving;
  import uim.platform.custom_domain.ports.repositories;
  import uim.platform.custom_domain.ports.gateways;
  import uim.platform.custom_domain.ports.messaging;
  import uim.platform.custom_domain.ports.storages;
  import uim.platform.custom_domain.ports.usecases;
  import uim.platform.custom_domain.ports.services;
}
