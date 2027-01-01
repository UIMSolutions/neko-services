/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Composition root of the server and the tests.
module uim.platform.custom_domain.composition.container;

import uim.platform.custom_domain.application;
import uim.platform.custom_domain.composition;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure;
import uim.platform.custom_domain.persistence;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

class CustomDomainContainer {
  CustomDomainConfig config;
  IDocumentStore store;
  IClock clock;
  CustomDomainRepositories repositories;
  CustomDomainPorts ports;
  LoggingAuditTrail audit;
  SecuritySetup security; /// authentication mode, token verifier and issuer
  ODataEngine engine; /// drives OData and REST

  /// store, clock and resolver may be injected (tests); defaults follow the configuration.
  this(CustomDomainConfig config, IDocumentStore store = null, IClock clock = null, IDnsResolver resolver = null) {
    this.config = config;
    this.store = store !is null ? store : createDocumentStore(config.storageSettings);
    this.clock = clock !is null ? clock : new SystemClock;
    setDefaultLanguage(config.defaultLanguage);

    // driven adapters
    repositories = createRepositories(this.store);
    auto r = repositories;
    audit = new LoggingAuditTrail(r.logs, this.clock);
    security = configureSecurity(config);
    auto hasher = new Pbkdf2PasswordHasher(config.passwordIterations);
    auto unitOfWork = cast(ICustomDomainUnitOfWork) this.store; // null: writes are persisted one by one

    // application
    T wire(T, Args...)(Args extra) {
      return new T(repositories, this.clock, audit, unitOfWork, config.policy, extra);
    }

    ports.domains = wire!ManageCustomDomainsUseCase();
    ICryptography cryptography = new OpenSslCryptography;
    // what the memory holds ends with the process, and so may its secret
    IKeyVault vault = new AesKeyVault(config.keySecret.length == 0 && config.storage == "memory" ? randomToken : config.keySecret);
    ports.keys = wire!ManagePrivateKeysUseCase(cryptography, vault);
    ports.certificates = wire!ManageCertificatesUseCase(cryptography, ports.keys);
    ports.delivery = wire!DeliverCertificatesUseCase(vault);
    ports.tlsConfigurations = wire!ManageTlsConfigurationsUseCase();
    ports.mappings = wire!ManageDomainMappingsUseCase();
    ports.trustedCertificates = wire!ManageTrustedCertificatesUseCase();
    ports.dnsRecords = wire!ManageDnsRecordsUseCase(resolver !is null ? resolver : new DnsClient(config.dnsServer));
    ports.statistics = new StatisticsService(repositories, this.clock, config.policy);

    // administration and header of the UI
    auto access = wire!AccessUseCase(cast(IPasswordHasher) hasher, security.issuer);
    if (security.loginEnabled) // changed roles and locks apply at once
      security.verifier = new CurrentRightsVerifier(security.verifier, access);
    ports.authentication = access;
    ports.users = access;
    ports.roles = wire!ManageRolesUseCase();
    ports.settings = wire!ManageSettingsUseCase();
    ports.health = new HealthService(new DocumentStoreProbe(this.store, config.storage, store !is null ? "" : config.storage == "file"
        ? config.dataFile : config.storage == "sqlite" ? config.sqliteFile : ""), (string m) {
      logServiceEvent("error", "the storage does not answer", Json(["error": Json(m)]));
    });
    ports.tenants = wire!ManageTenantsUseCase(ports.roles, ports.users);
    ports.auditLog = wire!AuditLogUseCase();
    ports.notifications = new NotificationService(repositories, this.clock, config.policy);
    ports.search = new SearchService(repositories, config.policy);
    ports.backups = wire!ManageBackupsUseCase(cast(IBackupFormat) new JsonBackupFormat);
    IExchangeFormat[] exchangeFormats;
    exchangeFormats ~= new JsonExchangeFormat;
    exchangeFormats ~= new YamlExchangeFormat;
    exchangeFormats ~= new CsvExchangeFormat;
    ports.exchange = wire!ExchangeDataUseCase(ports, exchangeFormats);

    ports.demoData = new DemoDataService(ports, cryptography, this.clock);

    // one engine for all driving adapters; the HTTP server switches on scope enforcement
    engine = customDomainEngine(ports, this.clock, config.maxPageSize);
  }

  /// The tenants of the workers: the provider and the active registered ones.
  string[] workerTenants() {
    return config.defaultTenant ~ ports.tenants.activeTenants();
  }

  /// First start: the built-in roles and, for the built-in login, the first
  /// administrator of the provider tenant. Returns the generated password
  /// ("" if one is configured or an administrator already exists).
  string bootstrap() {
    auto t = TenantId(config.defaultTenant);
    ports.roles.ensureBuiltInRoles(t);
    if (security.desktop !is null)
      ensureDesktopUser(t, security.desktop.user);
    if (security.mode != "jwt")
      return "";
    auto password = config.adminPassword.length ? config.adminPassword : randomToken(12);
    auto created = ports.users.ensureAdministrator(t, config.adminUser, password);
    return created && config.adminPassword.length == 0 ? password : "";
  }

  /// The profile of the user of the system. The password hash matches no
  /// password, so a server using the same data admits nobody with it.
  protected void ensureDesktopUser(TenantId t, string name) {
    auto u = repositories.users.findById(t, UserAccountId(name));
    if (!u.isNull)
      return;
    stampCreated!(UserAccount, UserAccountId)(u, t, UserId(systemActor), name, clock.now);
    u.passwordHash = "!";
    u.roles = [administratorRole];
    u.language = languageOf(config.defaultLanguage);
    repositories.users.save(u);
  }
}
