/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Commands for administrators with access to the computer and its storage.
/// They act as "system" with all rights; the audit log shows them.
module uim.platform.custom_domain.presentation.cli.commands;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure.configuration;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

/// Runs one command (not server, desktop or help) and returns its report.
string runCommand(const Arguments a, CustomDomainPorts ports, string providerTenant) {
  auto caller = Caller.system(systemActor);
  auto t = TenantId(a.tenant.length ? a.tenant : providerTenant);
  if (t.value != providerTenant)
    ports.tenants.get(TenantId(providerTenant), TenantEntryId(t.value), caller); // notFound

  if (a.command == Command.tlsFiles)
    return writeTlsFiles(a.file, ports.delivery.bundles(t, caller));
  auto format = formatOfFile(a.file);
  switch (a.command) {
  case Command.backup:
    writeTarget(a.file, ports.backups.create(t, a.tenant.length == 0, caller));
    return "Backup of " ~ (a.tenant.length ? "tenant " ~ a.tenant : "the whole service") ~ " written to " ~ a.file;
  case Command.restore:
    auto r = ports.backups.restore(t, readSource(a.file), caller);
    return "Restored " ~ r.records.to!string ~ " records of " ~ r.tenants.to!string ~ " tenant(s), backup of " ~ isoTimeText(r.createdAt);
  case Command.export_:
    writeTarget(a.file, ports.exchange.exportData(t, a.resource, format, caller));
    return "Exported to " ~ a.file;
  case Command.import_:
    auto r = ports.exchange.importData(t, a.resource, format, readSource(a.file), a.overwrite, caller);
    auto report = "Created " ~ r.created.to!string ~ ", changed " ~ r.updated.to!string ~ ", skipped " ~ r.skipped.to!string ~ ", refused "
      ~ r.problems.length.to!string;
    foreach (p; r.problems)
      report ~= "\n  " ~ p.resource ~ ", row " ~ p.row.to!string ~ ": " ~ p.reason.msg;
    return report;
  case Command.resetPassword:
    auto password = randomToken(12);
    UpdateUserRequest u;
    u.tenantId = t;
    u.actor = caller.user;
    u.id = a.user;
    u.password = password;
    u.locked = false;
    ports.users.updateUser(u);
    ports.users.unlockUser(t, UserAccountId(a.user), caller.user);
    return "New password of " ~ a.user ~ ": " ~ password;
  default:
    assert(false, "not a command of the command line");
  }
}

/// Writes the files of every domain into a directory and returns the report. "*.example.com" becomes
/// "_wildcard.example.com": no domain name contains an underscore.
string writeTlsFiles(string directory, const TlsBundle[] bundles) @trusted {
  import std.file : mkdirRecurse;
  import std.path : buildPath;

  mkdirRecurse(directory);
  auto report = "Certificates of " ~ bundles.length.to!string ~ " domain(s) written to " ~ directory;
  foreach (b; bundles) {
    auto file = buildPath(directory, b.domainName.startsWith("*.") ? "_wildcard" ~ b.domainName[1 .. $] : b.domainName);
    writePrivateFile(file ~ ".crt", b.certificatePem.strip ~ "\n");
    if (b.privateKeyPem.length)
      writePrivateFile(file ~ ".key", b.privateKeyPem);
    else
      report ~= "\n  " ~ b.domainName ~ ": the service does not have the private key, add " ~ file ~ ".key yourself";
    if (b.clientCaPem.length)
      writePrivateFile(file ~ ".ca.crt", b.clientCaPem);
  }
  return report;
}
