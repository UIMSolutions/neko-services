/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driven port: storage of aggregates by id.
module uim.platform.portal.ports.repositories.repository;

import uim.platform.portal.domain;

@safe:

interface IRepository(T, TId) {
  /// All entities (no particular order).
  T[] all();
  bool tryGet(TId id, out T entity);
  /// Insert or replace by `entity.id`.
  void save(T entity);
  /// False if there was no such entity.
  bool remove(TId id);
  size_t count();
}

alias ISiteRepository = IRepository!(Site, SiteId);
alias IRoleRepository = IRepository!(Role, RoleId);
alias IUserRepository = IRepository!(User, UserId);
alias IFileRepository = IRepository!(StoredFile, FileId);

/// The repositories of the portal, handed to the use cases together.
struct PortalRepositories {
  ISiteRepository sites;
  IRoleRepository roles;
  IUserRepository users;
  IFileRepository files;
}
