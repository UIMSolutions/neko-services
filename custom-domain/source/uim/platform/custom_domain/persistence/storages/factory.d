/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Selects the IDocumentStore implementation.
///   memory    in-process, lost on exit (tests, demos)
///   file      one JSON snapshot (a single process)
///   sqlite    one database file (a single host; the default of the desktop)
///   postgres  PostgreSQL (several instances)
///   mongodb   MongoDB (several instances)
module uim.platform.custom_domain.persistence.storages.factory;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.persistence;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

/// The stores are also the unit of work (ICustomDomainUnitOfWork).
IDocumentStore createDocumentStore(const StorageSettings s) {
  switch (s.kind) {
  case "memory":
    return new BatchingMemoryDocumentStore;
  case "file":
    enforce(s.dataFile.strip.length > 0, "storage 'file' needs a dataFile");
    return new BatchingFileDocumentStore(s.dataFile);
  case "sqlite":
    enforce(s.sqliteFile.strip.length > 0, "storage 'sqlite' needs a sqliteFile");
    return new SqliteDocumentStore(s.sqliteFile);
  case "postgres":
    version (CustomDomainPostgres)
      return new PostgresDocumentStore(s.postgresUrl);
    else
      throw new Exception("This program was built without PostgreSQL");
  case "mongodb":
    return new MongoDocumentStore(s.mongoUri, s.mongoDatabase);
  default:
    throw new Exception("Unknown storage '" ~ s.kind ~ "' (allowed: " ~ storageKinds.join(", ") ~ ")");
  }
}
