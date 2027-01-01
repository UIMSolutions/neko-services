/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Adapters of the IClock gateway.
module uim.platform.translation.infrastructure.clients.clock;

import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure;
import uim.platform.translation.ports;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

/// System clock (UTC).
class SystemClock : IClock {
  long now() {
    return nowStdTime();
  }
}

/// Settable clock for tests and simulations.
class ManualClock : IClock {
  long current;

  this(long start) {
    current = start;
  }

  long now() {
    return current;
  }

  void advance(long seconds) {
    current = plusSeconds(current, seconds);
  }
}

///
unittest {
  auto c = new ManualClock(100);
  c.advance(1);
  assert(c.now == 100 + hnsecsPerSecondL);
  assert(new SystemClock().now > 0);
}
