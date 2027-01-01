/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driven port: can the storage be reached?
module uim.platform.custom_domain.ports.storages.probe;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

interface IStorageProbe {
  string kind() const;
  /// Throws if it cannot be read, or not be written where that can be told without writing.
  void ping();
}
