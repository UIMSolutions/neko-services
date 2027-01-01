/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving port: backup and restore of the caller's tenant.
module neko.services.auditlog.ports.usecases.operations;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;

@safe:

interface IBackupUseCase {
  Json createBackup(const Caller caller);
  /// `acceptOtherTenant` allows a backup that was made in another tenant.
  RestoreReport restoreBackup(const Caller caller, Json backup, bool acceptOtherTenant);
}

/// Driving port: structured import and export for the caller's tenant.
interface ITransferUseCase {
  ExportedFile exportData(const Caller caller, string collection, string format, long from, long to);
  ImportReport importData(const Caller caller, string collection, string format, string content, bool dryRun);
}

/// Driving port: health of the service.
interface IHealthUseCase {
  HealthReport check();
  /// From now on the service reports "not ready", so that load balancers stop sending requests.
  void beginShutdown();
}
