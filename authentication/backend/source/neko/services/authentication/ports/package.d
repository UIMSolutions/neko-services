/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Ports: driving (use cases, services) and driven (repositories, storages,
/// messaging, gateways) interfaces of the hexagon.
module neko.services.authentication.ports;

public {
  import neko.services.authentication.ports.driving;
  import neko.services.authentication.ports.gateways;
  import neko.services.authentication.ports.messaging;
  import neko.services.authentication.ports.repositories;
  import neko.services.authentication.ports.services;
  import neko.services.authentication.ports.storages;
  import neko.services.authentication.ports.usecases;
}
