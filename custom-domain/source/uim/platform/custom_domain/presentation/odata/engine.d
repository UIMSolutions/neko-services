/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Binds the EDM model to the driving ports. The resulting engine serves
/// the OData and the REST controller. The use cases check the scopes of the
/// caller and record the changes in the audit log.
module uim.platform.custom_domain.presentation.odata.engine;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure.configuration;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

/// IEntitySetProvider that translates CustomDomainException.
class PortProvider : IEntitySetProvider {
  protected DelegateEntitySetProvider inner;

  this(DelegateEntitySetProvider inner) {
    this.inner = inner;
  }

  Json[] list(const RequestContext ctx) {
    return translated!(Json[])(() => inner.list(ctx));
  }

  Json get(const RequestContext ctx, string key) {
    return translated!Json(() => inner.get(ctx, key));
  }

  Json create(const RequestContext ctx, Json payload) {
    return translated!Json(() => inner.create(ctx, payload));
  }

  Json update(const RequestContext ctx, string key, Json payload) {
    return translated!Json(() => inner.update(ctx, key, payload));
  }

  void remove(const RequestContext ctx, string key) {
    translated!void(() { inner.remove(ctx, key); });
  }
}

/// The generic engine with localized messages (scopes, unknown properties, types).
class CustomDomainODataEngine : ODataEngine {
  this(ODataServiceModel model) {
    super(model);
  }

  override ODataPage query(const RequestContext ctx, string setName, const ODataQuery q) {
    return translated!ODataPage(() => super.query(ctx, setName, q));
  }

  override Json read(const RequestContext ctx, string setName, string key) {
    return translated!Json(() => super.read(ctx, setName, key));
  }

  override Json create(const RequestContext ctx, string setName, Json payload) {
    return translated!Json(() => super.create(ctx, setName, payload));
  }

  override Json update(const RequestContext ctx, string setName, string key, Json payload) {
    return translated!Json(() => super.update(ctx, setName, key, payload));
  }

  override void remove(const RequestContext ctx, string setName, string key) {
    translated!void(() { super.remove(ctx, setName, key); });
  }

  override Json invoke(const RequestContext ctx, string actionName, Json parameters) {
    return translated!Json(() => super.invoke(ctx, actionName, parameters));
  }
}

/// Lookups of one list, read once per request instead of once per row.
private struct Names {
  string[string] domains, keys, certificates, tls;

  static Names of(CustomDomainPorts ports, const RequestContext ctx, Caller caller) {
    Names n;
    auto t = tenantOf(ctx);
    foreach (e; ports.domains.list(t, caller))
      n.domains[e.id.value] = e.domainName;
    foreach (e; ports.keys.list(t, caller))
      n.keys[e.id.value] = e.subject;
    foreach (e; ports.certificates.list(t, caller))
      n.certificates[e.id.value] = e.name;
    foreach (e; ports.tlsConfigurations.list(t, caller))
      n.tls[e.id.value] = e.name;
    return n;
  }
}

ODataEngine customDomainEngine(CustomDomainPorts ports, IClock clock, size_t maxPageSize = 0) {
  auto engine = new CustomDomainODataEngine(customDomainModel());

  Caller caller(const RequestContext ctx) {
    return callerOf(ctx, engine.enforceScopes);
  }

  /// A maintained resource; prepare builds the row function (with its lookups) once per request.
  PortProvider resource(TEntity, TId, TInput)(IManageResource!(TEntity, TId, TInput) port,
    Json delegate(TEntity) @safe delegate(const RequestContext) @safe prepare) {
    auto p = new DelegateEntitySetProvider;
    p.onList = (const RequestContext ctx) {
      auto row = prepare(ctx);
      return port.list(tenantOf(ctx), caller(ctx)).map!(e => row(e)).array;
    };
    p.onGet = (const RequestContext ctx, string key) {
      auto e = port.get(tenantOf(ctx), TId(key), caller(ctx));
      return prepare(ctx)(e);
    };
    p.onCreate = (const RequestContext ctx, Json payload) {
      auto e = port.create(createCommandOf!TInput(ctx, engine.enforceScopes, payload));
      return prepare(ctx)(e);
    };
    p.onUpdate = (const RequestContext ctx, string key, Json payload) {
      auto e = port.update(updateCommandOf!TInput(ctx, engine.enforceScopes, key, payload));
      return prepare(ctx)(e);
    };
    p.onRemove = (const RequestContext ctx, string key) { port.remove(tenantOf(ctx), TId(key), caller(ctx)); };
    return new PortProvider(p);
  }

  // ── custom domains ───────────────────────────────────────────────────────
  Json delegate(CustomDomain) @safe domainRow(const RequestContext ctx) {
    auto names = Names.of(ports, ctx, caller(ctx));
    size_t[string] mapped;
    foreach (m; ports.mappings.list(tenantOf(ctx), caller(ctx)))
      mapped[m.customDomainId.value]++;
    return (CustomDomain e) {
      auto j = entityRow(e);
      j["certificateName"] = names.certificates.get(e.activeCertificateId.value, "");
      j["tlsConfigurationName"] = names.tls.get(e.tlsConfigurationId.value, "");
      j["mappingCount"] = mapped.get(e.id.value, 0);
      return j;
    };
  }

  Json delegate(Certificate) @safe certificateRow(const RequestContext ctx) {
    auto names = Names.of(ports, ctx, caller(ctx));
    auto now = clock.now;
    return (Certificate e) {
      auto j = entityRow(e);
      j["status"] = cast(string) e.statusAt(now);
      j["keySubject"] = names.keys.get(e.keyId.value, "");
      j["daysRemaining"] = e.validTo > 0 ? Json(e.daysRemaining(now)) : Json(null);
      return j;
    };
  }

  /// Rows of entities that belong to a domain.
  Json delegate(E) @safe ownedRow(E)(const RequestContext ctx) {
    auto names = Names.of(ports, ctx, caller(ctx));
    auto now = clock.now;
    return (E e) {
      auto j = entityRow(e);
      j["domainName"] = names.domains.get(e.customDomainId.value, "");
      static if (is(E == TrustedCertificate))
        j["status"] = cast(string) e.statusAt(now);
      return j;
    };
  }

  engine.provide("Domains", resource!(CustomDomain, CustomDomainId, CustomDomainInput)(ports.domains, &domainRow))
    .provide("PrivateKeys", resource!(PrivateKey, PrivateKeyId, PrivateKeyInput)(ports.keys, (const RequestContext ctx) {
      size_t[string] used;
      foreach (c; ports.certificates.list(tenantOf(ctx), caller(ctx)))
        used[c.keyId.value]++;
      return (PrivateKey e) { auto j = entityRow(e); j["certificateCount"] = used.get(e.id.value, 0); return j; };
    }))
    .provide("Certificates", resource!(Certificate, CertificateId, CertificateInput)(ports.certificates, &certificateRow))
    .provide("TlsConfigurations", resource!(TlsConfiguration, TlsConfigurationId, TlsConfigurationInput)(
      ports.tlsConfigurations, (const RequestContext ctx) {
      size_t[string] used;
      foreach (d; ports.domains.list(tenantOf(ctx), caller(ctx)))
        used[d.tlsConfigurationId.value]++;
      return (TlsConfiguration e) { auto j = entityRow(e); j["domainCount"] = used.get(e.id.value, 0); return j; };
    }))
    .provide("Mappings", resource!(DomainMapping, DomainMappingId, DomainMappingInput)(ports.mappings,
      &ownedRow!DomainMapping))
    .provide("TrustedCertificates", resource!(TrustedCertificate, TrustedCertificateId, TrustedCertificateInput)(
      ports.trustedCertificates, &ownedRow!TrustedCertificate))
    .provide("DnsRecords", resource!(DnsRecord, DnsRecordId, DnsRecordInput)(ports.dnsRecords, &ownedRow!DnsRecord));

  auto statistics = new DelegateEntitySetProvider;
  statistics.keyProperty = "tenantId";
  statistics.onGet = (const RequestContext ctx, string key) => statisticsRow(ports.statistics.compute(tenantOf(ctx)));
  engine.provide("Statistics", new PortProvider(statistics));

  auto settings = new DelegateEntitySetProvider;
  settings.keyProperty = "tenantId";
  settings.onGet = (const RequestContext ctx, string key) => settingsRow(ports.settings.get(tenantOf(ctx), caller(ctx)), tenantOf(ctx));
  settings.onUpdate = (const RequestContext ctx, string key, Json p) => settingsRow(ports.settings.update(tenantOf(ctx),
      changesOf!TenantSettingsInput(p), caller(ctx)), tenantOf(ctx));
  engine.provide("Settings", new PortProvider(settings));

  // ── actions ──────────────────────────────────────────────────────────────
  engine.handle("ActivateDomain", (const RequestContext ctx, Json p) => translated!Json(() => domainRow(ctx)(
      ports.domains.activate(tenantOf(ctx), CustomDomainId(textOf(p, "id")), caller(ctx)))));
  engine.handle("DeactivateDomain", (const RequestContext ctx, Json p) => translated!Json(() => domainRow(ctx)(
      ports.domains.deactivate(tenantOf(ctx), CustomDomainId(textOf(p, "id")), caller(ctx)))));
  engine.handle("ActivateCertificate", (const RequestContext ctx, Json p) => translated!Json(() => certificateRow(ctx)(
      ports.certificates.activate(tenantOf(ctx), CertificateId(textOf(p, "id")), listOf(p, "domains"), caller(ctx)))));
  engine.handle("DeactivateCertificate", (const RequestContext ctx, Json p) => translated!Json(() => certificateRow(ctx)(
      ports.certificates.deactivate(tenantOf(ctx), CertificateId(textOf(p, "id")), caller(ctx)))));
  engine.handle("RenewCertificate", (const RequestContext ctx, Json p) => translated!Json(() => certificateRow(ctx)(
      ports.certificates.renew(tenantOf(ctx), CertificateId(textOf(p, "id")), caller(ctx)))));
  engine.handle("CheckDnsRecord", (const RequestContext ctx, Json p) => translated!Json(() => ownedRow!DnsRecord(ctx)(
      ports.dnsRecords.check(tenantOf(ctx), DnsRecordId(textOf(p, "id")), caller(ctx)))));
  engine.handle("SeedDemoData", (const RequestContext ctx, Json p) => translated!Json(() {
      auto r = ports.demoData.seed(tenantOf(ctx), caller(ctx));
      return Json(["domains": Json(r.domains), "certificates": Json(r.certificates), "mappings": Json(r.mappings),
        "dnsRecords": Json(r.dnsRecords)]);
    }));

  // ── tenants, roles, users, audit log ─────────────────────────────────────
  engine.provide("Tenants", resource!(TenantEntry, TenantEntryId, TenantInput)(ports.tenants,
      (const RequestContext ctx) => (TenantEntry e) {
      auto t = TenantId(e.id.value);
      return tenantRow(e, ports.statistics.compute(t).domains, ports.users.listUsers(t).length);
    }));
  engine.provide("Roles", resource!(Role, RoleId, RoleInput)(ports.roles, (const RequestContext ctx) {
      auto users = ports.users.listUsers(tenantOf(ctx));
      return (Role r) => roleRow(r, users.count!(u => u.hasRole(r.id.value)));
    }));

  Json rowOf(const RequestContext ctx, UserAccount u) {
    return userRow(u, ports.users.scopesOf(tenantOf(ctx), u), clock.now);
  }

  auto users = new DelegateEntitySetProvider;
  users.onList = (const RequestContext ctx) => ports.users.listUsers(tenantOf(ctx)).map!(u => rowOf(ctx, u)).array;
  users.onGet = (const RequestContext ctx, string key) => rowOf(ctx, ports.users.getUser(tenantOf(ctx), UserAccountId(key)));
  users.onCreate = (const RequestContext ctx, Json p) => rowOf(ctx, ports.users.createUser(createUserRequest(ctx, p)));
  users.onUpdate = (const RequestContext ctx, string key, Json p) => rowOf(ctx, ports.users.updateUser(
      updateUserRequest(ctx, key, p)));
  users.onRemove = (const RequestContext ctx, string key) {
    ports.users.deleteUser(tenantOf(ctx), UserAccountId(key), actorOf(ctx));
  };
  engine.provide("Users", new PortProvider(users));

  auto logs = new DelegateEntitySetProvider;
  logs.onList = (const RequestContext ctx) => ports.auditLog.list(tenantOf(ctx)).map!(e => logEntryRow(e)).array;
  logs.onGet = (const RequestContext ctx, string key) => logEntryRow(ports.auditLog.get(tenantOf(ctx), LogEntryId(key)));
  engine.provide("LogEntries", new PortProvider(logs));

  engine.handle("UnlockUser", (const RequestContext ctx, Json p) => translated!Json(() => rowOf(ctx,
      ports.users.unlockUser(tenantOf(ctx), UserAccountId(textOf(p, "id")), actorOf(ctx)))));
  engine.handle("PurgeLogs", (const RequestContext ctx, Json p) => translated!Json(() => Json([
      "entries": Json(ports.auditLog.purge(tenantOf(ctx), actorOf(ctx)).entries)
    ])));

  engine.maxPageSize = maxPageSize;
  engine.verify();
  return engine;
}
