/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Backups and the exchange of data.
module uim.platform.custom_domain.application.dtos.backup;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

/// Every record of a tenant.
struct TenantData {
  TenantId tenantId;
  CustomDomain[] domains;
  PrivateKey[] keys;
  KeyMaterial[] keyMaterial; /// encrypted: of use only with the same secret
  Certificate[] certificates;
  TlsConfiguration[] tlsConfigurations;
  DomainMapping[] mappings;
  TrustedCertificate[] trustedCertificates;
  DnsRecord[] dnsRecords;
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
      "domains", "keys", "keyMaterial", "certificates", "tlsConfigurations", "mappings", "trustedCertificates", "dnsRecords", "roles", "users",
      "logs", "settings", "tenants"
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
  CustomDomainException reason;
}

struct ImportResult {
  size_t created;
  size_t updated;
  size_t skipped; /// already there
  ImportProblem[] problems;
}
