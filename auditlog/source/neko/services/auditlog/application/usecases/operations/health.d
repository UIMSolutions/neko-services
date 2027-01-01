/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.application.usecases.operations.health;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application;

@safe:

class HealthUseCase : IHealthUseCase {
  protected IDocumentStorage storage;
  protected string version_;
  private long startedAt;
  private bool draining;

  this(IDocumentStorage storage, string version_) {
    this.storage = storage;
    this.version_ = version_;
    startedAt = currentTimestamp();
  }

  HealthReport check() {
    HealthReport report;
    report.version_ = version_;
    report.uptimeSeconds = (currentTimestamp() - startedAt) / 10_000_000L;
    auto component = ComponentHealth("storage", "UP", storage.kind);
    try
      storage.ping();
    catch (Exception e) {
      component.status = "DOWN";
      // Health is public, so the reason goes to the log only
      logError("auditlog: storage %s is not available: %s", storage.kind, e.msg);
    }
    report.components = [component];
    report.status = component.status == "DOWN" ? "DOWN" : (draining ? "DRAINING" : "UP");
    return report;
  }

  void beginShutdown() {
    draining = true;
  }
}
