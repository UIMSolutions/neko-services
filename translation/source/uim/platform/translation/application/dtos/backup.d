/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Backups and the exchange of data.
module uim.platform.translation.application.dtos.backup;

import uim.platform.translation.application.dtos;
import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// Every record of a tenant.
struct TenantData {
  TenantId tenantId;
  TranslationProject[] projects;
  ProjectText[] texts;
  ProjectFile[] files;
  GlossaryEntry[] glossary;
  CompanyMltr[] mltrs;
  MltrFile[] mltrFiles;
  TranslationJob[] jobs;
  Role[] roles;
  UserAccount[] users;
  LogEntry[] logs;
  TenantSettings[] settings;
  TenantEntry[] tenants; /// the registry: provider tenant in a backup of the service only

  size_t records() const {
    size_t n;
    static foreach (name; listNames)
      n += __traits(getMember, this, name).length;
    return n;
  }

  /// The names of the lists above.
  enum string[] listNames = [
      "projects", "texts", "files", "glossary", "mltrs", "mltrFiles", "jobs", "roles", "users", "logs", "settings", "tenants"
    ];
}

/// The content of a backup.
struct BackupSet {
  bool wholeService; /// all tenants and the registry, else one tenant
  long createdAt; /// std time
  string createdBy;
  TenantData[] tenants;
}

struct RestoreResult {
  size_t tenants;
  size_t records;
  long createdAt; /// of the backup
}

/// A line of an import that was refused.
struct ImportProblem {
  string resource;
  size_t row; /// from 1
  TranslationException reason;
}

struct ImportResult {
  size_t created;
  size_t updated;
  size_t skipped; /// already there
  ImportProblem[] problems;
}
