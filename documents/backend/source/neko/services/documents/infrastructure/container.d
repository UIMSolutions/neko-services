/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Composition root: wires adapters, repositories and use cases.
module neko.services.documents.infrastructure.container;

import vibe.core.log;
import neko.services.documents.domain;
import neko.services.documents.application;
import neko.services.documents.ports;
import neko.services.documents.persistence;
import neko.services.documents.infrastructure.configuration;
import neko.services.documents.infrastructure.security;
import neko.services.documents.infrastructure.workers;

@safe:

/// Driving ports handed to the presentation adapters.
struct UseCases {
  IAuthenticationUseCase authentication;
  IUserManagementUseCase users;
  IRepositoryUseCase repositories;
  IFolderUseCase folders;
  IDocumentUseCase documents;
  IVersionUseCase versions;
  IShareUseCase shares;
  IPermissionUseCase permissions;
  IFavoriteUseCase favorites;
  IDashboardUseCase dashboard;
  IMaintenanceUseCase maintenance;
}

/// Optional replacements of driven adapters (tests).
struct Overrides {
  ISnapshotStorage storage;
  IContentStore content;
}

class Container {
  DocumentsConfig config;
  UseCases useCases;
  Stores stores;
  SnapshotWorker snapshots;
  MaintenanceWorker maintenanceWorker;
  BootstrapResult bootstrap;
  /// true if the JWT secret was generated (tokens do not survive restarts)
  bool ephemeralJwtSecret;

  MemoryUserRepository userRepo;
  MemoryRefreshTokenRepository refreshTokens;

  this(DocumentsConfig config, Overrides overrides = Overrides.init) {
    this.config = config;
    auto secrets = new SecureSecretGenerator;
    auto hasher = new Pbkdf2PasswordHasher(config.passwordIterations);

    // ── driven adapters ──────────────────────────────────────────────────
    userRepo = new MemoryUserRepository;
    refreshTokens = new MemoryRefreshTokenRepository;
    auto repositories = new MemoryTenantRepository!Repository(Collections.repositories);
    auto folders = new MemoryTenantRepository!Folder(Collections.folders);
    auto documents = new MemoryTenantRepository!Document(Collections.documents);
    auto versions = new MemoryTenantRepository!DocumentVersion(Collections.versions);
    auto shares = new MemoryShareRepository;
    auto permissions = new MemoryTenantRepository!Permission(Collections.permissions);
    auto favorites = new MemoryTenantRepository!Favorite(Collections.favorites);

    ISnapshotStorage storage = overrides.storage;
    if (storage is null)
      storage = config.usesFileStorage
        ? cast(ISnapshotStorage) new JsonFileSnapshotStorage(config.dataDir)
        : new MemorySnapshotStorage;
    IContentStore content = overrides.content;
    if (content is null)
      content = config.usesFileStorage
        ? cast(IContentStore) new FileContentStore(config.contentDirectory)
        : new MemoryContentStore;

    snapshots = new SnapshotWorker(storage, [
      cast(ISnapshotable) repositories, folders, documents, versions, shares, permissions, favorites,
      userRepo, refreshTokens
    ]);
    if (config.usesFileStorage || overrides.storage !is null)
      snapshots.restore();

    stores = Stores(repositories, folders, documents, versions, shares, permissions, favorites, content);

    // ── security ─────────────────────────────────────────────────────────
    auto secret = config.jwtSecret;
    if (secret.length == 0) {
      secret = secrets.randomToken(48);
      ephemeralJwtSecret = true;
    }
    auto localTokens = new Hs256TokenService(secret, config.jwtIssuer, config.jwtAudience);
    ITokenService[] external;
    if (config.xsuaa.enabled && config.xsuaa.verificationKey.length > 0)
      external ~= new XsuaaTokenVerifier(config.xsuaa.verificationKey, config.xsuaa.xsappname, config.xsuaa.clientId);

    AuthSettings auth;
    auth.issuer = config.jwtIssuer;
    auth.audience = config.jwtAudience;
    auth.defaultTenant = config.defaultTenant;
    auth.accessTokenTtlSeconds = config.accessTokenTtlSeconds;
    auth.refreshTokenTtlSeconds = config.refreshTokenTtlSeconds;

    // ── use cases ────────────────────────────────────────────────────────
    auto access = new AccessService(stores);
    auto cascade = new CascadeService(stores);
    useCases.authentication = new AuthenticationService(userRepo, refreshTokens, localTokens, external, hasher, secrets, auth);
    useCases.users = new UserManagementService(userRepo, refreshTokens, hasher);
    useCases.repositories = new RepositoryService(stores, access, cascade);
    useCases.folders = new FolderService(stores, access, cascade);
    useCases.documents = new DocumentService(stores, access, cascade);
    useCases.versions = new VersionService(stores, access, config.maxUploadBytes);
    useCases.shares = new ShareService(stores, access, secrets,
        ShareSettings(config.linkSharesEnabled, config.maxLinkShareDays));
    useCases.permissions = new PermissionService(stores, access);
    useCases.favorites = new FavoriteService(stores, access);
    useCases.dashboard = new DashboardService(stores, access);
    useCases.maintenance = new MaintenanceService(shares, refreshTokens);

    // ── first start ──────────────────────────────────────────────────────
    bootstrap = new BootstrapService(userRepo, repositories, hasher, secrets)
      .run(TenantId(config.defaultTenant), config.adminUser, config.adminPassword, config.defaultRepository);
    if (bootstrap.adminCreated || bootstrap.repositoryCreated)
      snapshots.flush();

    maintenanceWorker = new MaintenanceWorker(useCases.maintenance);
  }

  void startWorkers() {
    snapshots.start(config.snapshotIntervalSeconds);
    maintenanceWorker.start(config.maintenanceIntervalMinutes);
  }
}
