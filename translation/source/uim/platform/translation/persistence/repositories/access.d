/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Repositories of the administration and the bundle of all repositories.
module uim.platform.translation.persistence.repositories.access;

import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.persistence;
import uim.platform.translation.ports;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

alias GenericRepository(E, TId) = DocumentRepository!(E, TId, entityToRecord!E, recordToEntity!(E, TId));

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
TranslationRepositories createRepositories(IDocumentStore store) {
  TranslationRepositories r;
  r.settings = new GenericRepository!(TenantSettings, TenantSettingsId)(store, Collections.settings);
  r.projects = new TranslationProjectRepository(store);
  r.texts = new ProjectTextRepository(store);
  r.glossary = new GlossaryRepository(store);
  r.files = new ProjectFileRepository(store);
  r.mltrs = new GenericRepository!(CompanyMltr, CompanyMltrId)(store, Collections.mltrs);
  r.mltrFiles = new MltrFileRepository(store);
  r.jobs = new TranslationJobRepository(store);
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
