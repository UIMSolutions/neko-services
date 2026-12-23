/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Composition: wires the driven adapters into the use cases.
module uim.platform.portal.infrastructure.container;

import std.path : buildPath;
import uim.platform.portal.domain;
import uim.platform.portal.ports;
import uim.platform.portal.application;
import uim.platform.portal.persistence;
import uim.platform.portal.infrastructure.configuration;
import uim.platform.portal.infrastructure.security;
import uim.platform.portal.infrastructure.monitoring;

@safe:

class Container {
  AppConfig config;
  PortalRepositories repos;
  IBlobStorage blobs;
  IPasswordHasher hasher;
  JwtService jwt;
  RequestMetrics metrics;

  IAuthenticate auth;
  IManageSites sites;
  IManageRoles roles;
  IManageUsers users;
  IManageFiles files;
}

Container buildContainer(AppConfig config, uint passwordIterations = 210_000) {
  auto c = new Container;
  c.config = config;
  if (config.storage == "memory") {
    c.repos = PortalRepositories(new MemoryRepository!(Site, SiteId), new MemoryRepository!(Role, RoleId),
      new MemoryRepository!(User, UserId), new MemoryRepository!(StoredFile, FileId));
    c.blobs = new MemoryBlobStorage;
  }
  else {
    auto dir = config.dataDir;
    c.repos = PortalRepositories(new JsonFileRepository!(Site, SiteId)(dir, "sites"),
      new JsonFileRepository!(Role, RoleId)(dir, "roles"),
      new JsonFileRepository!(User, UserId)(dir, "users"),
      new JsonFileRepository!(StoredFile, FileId)(dir, "files"));
    c.blobs = new FileSystemBlobStorage(buildPath(dir, "blobs"));
  }
  c.hasher = new Pbkdf2PasswordHasher(passwordIterations);
  c.jwt = new JwtService(config.jwtSecret.length ? config.jwtSecret : randomToken(), config.jwtTtlMinutes * 60L);
  c.metrics = new RequestMetrics;

  c.auth = new AuthenticateUser(c.repos, c.hasher);
  c.sites = new ManageSites(c.repos.sites);
  c.roles = new ManageRoles(c.repos);
  c.users = new ManageUsers(c.repos, c.hasher);
  c.files = new ManageFiles(c.repos.files, c.blobs, config.maxUploadBytes);
  return c;
}
