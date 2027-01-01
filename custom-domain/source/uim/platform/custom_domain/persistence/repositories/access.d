/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Repositories of the administration and the bundle of all repositories.
module uim.platform.custom_domain.persistence.repositories.access;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.persistence;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

private alias GenericRepository(E, TId) = DocumentRepository!(E, TId, entityToRecord!E, recordToEntity!(E, TId));

class RoleRepository : GenericRepository!(Role, RoleId), IRoleRepository {
  this(IDocumentStore store) {
    super(store, Collections.roles);
  }
}

class UserAccountRepository : GenericRepository!(UserAccount, UserAccountId), IUserAccountRepository {
  this(IDocumentStore store) {
    super(store, Collections.users);
  }
}

class TenantEntryRepository : GenericRepository!(TenantEntry, TenantEntryId), ITenantEntryRepository {
  this(IDocumentStore store) {
    super(store, Collections.tenants);
  }

  size_t purgeTenant(TenantId t) {
    size_t n;
    foreach (c; allCollections)
      foreach (doc; store.all(c, t.value))
        if (store.remove(c, t.value, textField(doc, "id")))
          n++;
    return n;
  }
}

class LogEntryRepository : GenericRepository!(LogEntry, LogEntryId), ILogEntryRepository {
  this(IDocumentStore store) {
    super(store, Collections.logs);
  }

  size_t removeBefore(TenantId t, long cutoff) {
    size_t n;
    foreach (doc; store.all(collection, t.value))
      if (longField(doc, "createdAt") < cutoff && store.remove(collection, t.value, textField(doc, "id")))
        n++;
    return n;
  }

  LogEntry[] findSince(TenantId t, long since) {
    LogEntry[] entries;
    foreach (doc; store.all(collection, t.value))
      if (longField(doc, "createdAt") >= since)
        entries ~= recordToEntity!(LogEntry, LogEntryId)(doc);
    entries.sort!((a, b) => a.createdAt > b.createdAt);
    return entries;
  }
}

/// All repositories over one document store.
CustomDomainRepositories createRepositories(IDocumentStore store) {
  CustomDomainRepositories r;
  r.settings = new GenericRepository!(TenantSettings, TenantSettingsId)(store, Collections.settings);
  r.domains = new GenericRepository!(CustomDomain, CustomDomainId)(store, Collections.domains);
  r.keys = new GenericRepository!(PrivateKey, PrivateKeyId)(store, Collections.keys);
  r.keyMaterial = new GenericRepository!(KeyMaterial, PrivateKeyId)(store, Collections.keyMaterial);
  r.certificates = new GenericRepository!(Certificate, CertificateId)(store, Collections.certificates);
  r.tlsConfigurations = new GenericRepository!(TlsConfiguration, TlsConfigurationId)(store, Collections.tlsConfigurations);
  r.mappings = new GenericRepository!(DomainMapping, DomainMappingId)(store, Collections.mappings);
  r.trustedCertificates = new GenericRepository!(TrustedCertificate, TrustedCertificateId)(store, Collections.trustedCertificates);
  r.dnsRecords = new GenericRepository!(DnsRecord, DnsRecordId)(store, Collections.dnsRecords);
  r.tenants = new TenantEntryRepository(store);
  r.roles = new RoleRepository(store);
  r.users = new UserAccountRepository(store);
  r.logs = new LogEntryRepository(store);
  return r;
}

///
unittest {
  auto repos = createRepositories(new MemoryDocumentStore);
  auto t = TenantId("t");
  foreach (i, at; [10L, 20L, 30L]) {
    LogEntry e;
    e.id = LogEntryId("e" ~ i.to!string);
    e.tenantId = t;
    e.createdAt = at;
    e.eventType = "x";
    repos.logs.save(e);
  }
  assert(repos.logs.findSince(t, 20).map!(e => e.id.value).array == ["e2", "e1"], "newest first");
  assert(repos.logs.removeBefore(t, 25) == 2 && repos.logs.countAll(t) == 1);
  assert(repos.tenants.purgeTenant(t) == 1 && repos.logs.countAll(t) == 0);
}
