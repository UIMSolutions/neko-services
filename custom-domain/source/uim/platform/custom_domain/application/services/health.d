/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Readiness: the storage answers and the process is not about to stop.
module uim.platform.custom_domain.application.services.health;

import uim.platform.custom_domain.application;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

class HealthService : ICheckHealth {
  protected IStorageProbe storage;
  protected void delegate(string) @safe onFailure; /// for the log: the answer tells no details
  protected bool draining;
  private bool wasUp = true;

  this(IStorageProbe storage, void delegate(string) @safe onFailure = null) {
    this.storage = storage;
    this.onFailure = onFailure;
  }

  HealthReport check() {
    auto up = true;
    try
      storage.ping();
    catch (Exception e) {
      up = false;
      if (wasUp && onFailure !is null)
        onFailure(e.msg);
    }
    wasUp = up;
    return HealthReport(up && !draining, [ComponentHealth("storage", storage.kind, up)]);
  }

  void drain() {
    draining = true;
  }
}

///
unittest {
  static class Probe : IStorageProbe {
    bool works = true;
    string kind() const {
      return "test";
    }

    void ping() {
      enforce(works, "password=secret");
    }
  }

  auto probe = new Probe;
  string[] log;
  auto h = new HealthService(probe, (string m) { log ~= m; });
  assert(h.check.ready && h.check.components == [ComponentHealth("storage", "test", true)]);
  probe.works = false;
  assert(!h.check.ready && !h.check.components[0].up && log.length == 1, "one line for one outage");
  probe.works = true;
  assert(h.check.ready);
  h.drain();
  assert(!h.check.ready && h.check.components[0].up);
}
