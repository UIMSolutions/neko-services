/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driven port for grouping many writes (cascades, housekeeping, demo
/// content) so that the storage persists them at once:
/// the file store writes its snapshot once per batch, SQLite commits one
/// transaction. IDocumentStore itself is the shared port of uim.service.
module uim.platform.custom_domain.ports.storages.unit_of_work;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

interface ICustomDomainUnitOfWork {
  /// Run work; writes inside are persisted when the outermost batch ends
  /// If work throws, the file store, SQLite and PostgreSQL drop all of them;
  /// the memory store and MongoDB keep those already made.
  void batch(scope void delegate() @safe work);
}

/// Runs the work directly (stores that persist every write cheaply).
class ImmediateCustomDomainUnitOfWork : ICustomDomainUnitOfWork {
  void batch(scope void delegate() @safe work) {
    work();
  }
}
