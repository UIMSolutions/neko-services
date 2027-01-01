/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving port: is the service able to answer?
module uim.platform.custom_domain.ports.usecases.health;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

struct ComponentHealth {
  string name; /// "storage"
  string kind; /// "postgres"
  bool up;
}

struct HealthReport {
  bool ready; /// requests can be answered
  ComponentHealth[] components;
}

interface ICheckHealth {
  HealthReport check();
  /// Not ready from now on: the process is about to stop.
  void drain();
}
