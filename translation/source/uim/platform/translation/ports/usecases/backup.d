/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving ports: backup and restore, export and import.
module uim.platform.translation.ports.usecases.backup;

import uim.platform.translation.application.dtos;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

interface IManageBackups {
  /// The backup of a tenant, or of the whole service (provider tenant). Admin.
  /// It contains password hashes and the audit log, but no passwords.
  string create(TenantId t, bool wholeService, const Caller caller);
  /// Replace the data by that of a backup; all or nothing. Admin.
  /// A backup of the service can only be restored in the provider tenant.
  RestoreResult restore(TenantId t, string backup, const Caller caller);
}

interface IExchangeData {
  /// Projects, texts with their translations and the glossary as JSON, or one
  /// of these as CSV. Read.
  string exportData(TenantId t, string resource, DataFormat format, const Caller caller);
  /// Create the records, and change existing ones with the same id if overwrite is set. Write.
  ImportResult importData(TenantId t, string resource, DataFormat format, string data, bool overwrite, const Caller caller);
}
