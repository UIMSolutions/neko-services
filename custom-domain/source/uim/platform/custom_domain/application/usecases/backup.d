/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Backup and restore (Admin).
///
/// A backup is read and checked completely before anything is replaced:
/// format and checksum, every record, the references between them, domain
/// names of other tenants, quotas and that an administrator remains.
/// Restoring replaces the data of the tenant; then again
///   users and roles  stay if the backup has no users (e.g. one of the desktop)
///   audit log        only gains entries, so a restore cannot hide what happened
///   tenant registry  is part of a backup of the whole service only
module uim.platform.custom_domain.application.usecases.backup;

import uim.platform.custom_domain.application;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

class ManageBackupsUseCase : CustomDomainInteractor, IManageBackups {
  protected IBackupFormat format;

  this(CustomDomainRepositories repos, IClock clock, IAuditTrail audit, ICustomDomainUnitOfWork unitOfWork, CustomDomainPolicy policy,
    IBackupFormat format) {
    super(repos, clock, audit, unitOfWork, policy);
    this.format = format;
  }

  string create(TenantId t, bool wholeService, const Caller caller) {
    authorize(t, wholeService, caller);
    BackupSet b;
    b.wholeService = wholeService;
    b.createdAt = now;
    b.createdBy = caller.user.value;
    foreach (tenant; wholeService ? allTenants : [t])
      b.tenants ~= read(tenant, wholeService);
    emit("backup.created", t, caller.user, wholeService ? "service" : t.value, [
        "tenants": b.tenants.length.to!string, "records": b.tenants.map!(d => d.records).sum.to!string
      ]);
    return format.encode(b);
  }

  RestoreResult restore(TenantId t, string backup, const Caller caller) {
    caller.require(adminScope); // before anything is parsed
    auto b = format.decode(backup);
    if (policy.singleUser)
      foreach (ref d; b.tenants) {
        d.users = null;
        d.roles = null;
      }
    authorize(t, b.wholeService, caller);
    check(t, b);

    auto before = (b.wholeService ? allTenants : [t]).map!(tenant => read(tenant, b.wholeService)).array;
    try
      batch(() { replace(before, b.tenants, b.wholeService); });
    catch (Exception e) {
      // stores without transactions: put the former data back
      batch(() { replace(b.tenants, before, b.wholeService, true); });
      throw e;
    }
    RestoreResult r;
    r.tenants = b.tenants.length;
    r.records = b.tenants.map!(d => d.records).sum;
    r.createdAt = b.createdAt;
    emit("backup.restored", t, caller.user, b.wholeService ? "service" : t.value, [
        "createdAt": isoTimeText(b.createdAt), "records": r.records.to!string
      ]);
    return r;
  }

  protected void authorize(TenantId t, bool wholeService, const Caller caller) {
    caller.require(adminScope);
    if (wholeService && t.value != policy.providerTenant)
      throw CustomDomainException.forbidden("rule.providerOnly", policy.providerTenant);
  }

  protected TenantId[] allTenants() {
    auto provider = TenantId(policy.providerTenant);
    return provider ~ repos.tenants.findAll(provider).map!(e => TenantId(e.id.value)).array;
  }

  protected TenantData read(TenantId t, bool wholeService) {
    TenantData d;
    d.tenantId = t;
    static foreach (name; TenantData.listNames)
      static if (name != "tenants")
        __traits(getMember, d, name) = __traits(getMember, repos, name).findAll(t);
    if (policy.singleUser) {
      d.users = null;
      d.roles = null;
    }
    if (wholeService && t.value == policy.providerTenant)
      d.tenants = repos.tenants.findAll(t);
    return d;
  }

  // ── checks ────────────────────────────────────────────────────────────────

  protected static CustomDomainException inconsistent(string detail) {
    return CustomDomainException.invalid("error.backupContent", detail);
  }

  protected void check(TenantId t, const BackupSet b) @trusted {
    auto provider = TenantId(policy.providerTenant);
    const(TenantEntry)[] registry = repos.tenants.findAll(provider);
    if (b.wholeService) {
      auto own = b.tenants.find!(d => d.tenantId == provider);
      if (own.empty)
        throw inconsistent(provider.value);
      registry = own.front.tenants;
      foreach (d; b.tenants)
        if (d.tenantId != provider && !registry.any!(e => e.id.value == d.tenantId.value))
          throw inconsistent(d.tenantId.value);
    } else if (b.tenants.length != 1 || b.tenants[0].tenantId != t)
      throw CustomDomainException.ruleViolation("rule.backupTenant", b.tenants.map!(d => d.tenantId.value).join(", "), t.value);

    string[string] owners; // domain name → tenant
    if (!b.wholeService)
      foreach (other; allTenants.filter!(o => o != t))
        foreach (d; repos.domains.findAll(other))
          owners[d.domainName] = other.value;
    foreach (d; b.tenants) {
      checkRecords(d, b.wholeService && d.tenantId == provider);
      foreach (e; d.domains) {
        if (e.domainName in owners)
          throw CustomDomainException.conflict("rule.domainTaken", e.domainName);
        owners[e.domainName] = d.tenantId.value;
      }
      foreach (e; registry.filter!(e => e.id.value == d.tenantId.value)) {
        auto q = e.quota;
        void limit(string rule, long allowed, size_t used) {
          if (allowed > 0 && used > allowed)
            throw CustomDomainException.ruleViolation(rule, d.tenantId.value, allowed.to!string);
        }

        limit("rule.quotaDomains", q.domains, d.domains.length);
        limit("rule.quotaCertificates", q.certificates, d.certificates.length);
        limit("rule.quotaUsers", q.users, d.users.length);
      }
    }
  }

  /// The records of one tenant: valid, unique, of this tenant, and complete.
  protected static void checkRecords(const TenantData d, bool withRegistry) {
    requireId(d.tenantId.value, "tenant");
    static foreach (name; TenantData.listNames) {
      {
        bool[string] ids;
        foreach (e; __traits(getMember, d, name)) {
          if (e.tenantId != d.tenantId || e.id.value in ids || !isValidId(e.id.value))
            throw inconsistent(name ~ " " ~ e.id.value);
          ids[e.id.value] = true;
          e.validate();
        }
      }
    }
    if (d.tenants.length && !withRegistry)
      throw inconsistent("tenants");

    bool has(T, TId)(const T[] list, TId id) {
      return id.isNull || list.any!(e => e.id == id);
    }

    foreach (e; d.domains)
      if (!has(d.tlsConfigurations, e.tlsConfigurationId) || !has(d.certificates, e.activeCertificateId))
        throw inconsistent(e.domainName);
    foreach (e; d.certificates)
      if (!has(d.keys, e.keyId))
        throw inconsistent(e.name);
    foreach (e; d.keys)
      if (e.managed && !d.keyMaterial.any!(m => m.id == e.id))
        throw inconsistent(e.subject);
    foreach (e; d.keyMaterial)
      if (!d.keys.any!(k => k.id == e.id && k.managed))
        throw inconsistent(e.id.value);
    foreach (e; d.mappings)
      if (!has(d.domains, e.customDomainId))
        throw inconsistent(e.customRoute);
    foreach (e; d.trustedCertificates)
      if (!has(d.domains, e.customDomainId))
        throw inconsistent(e.subjectDn);
    foreach (e; d.dnsRecords)
      if (!has(d.domains, e.customDomainId))
        throw inconsistent(e.hostname);
    foreach (r; d.roles)
      normalizeScopes(r.scopes);
    if (d.users.length && !d.users.any!(u => !u.locked && effectiveScopes(d.roles, u.roles).canFind(adminScope)))
      throw CustomDomainException.ruleViolation("rule.lastAdmin");
  }

  // ── replacement ───────────────────────────────────────────────────────────

  /// undo: exactly the new state, also of users, roles and the audit log.
  protected void replace(const TenantData[] before, const TenantData[] after, bool wholeService, bool undo = false) {
    foreach (d; before) {
      auto next = after.find!(a => a.tenantId == d.tenantId);
      auto keepsUsers = !undo && !next.empty && next.front.users.length == 0;
      static foreach (name; TenantData.listNames) {
        {
          enum isAccess = name == "users" || name == "roles";
          if (!(isAccess && keepsUsers) && !(name == "logs" && !undo && !next.empty) && (name != "tenants" || wholeService))
            foreach (e; __traits(getMember, d, name))
              __traits(getMember, repos, name).removeById(d.tenantId, e.id);
        }
      }
    }
    foreach (d; after) {
      static foreach (name; TenantData.listNames) {
        {
          enum isAccess = name == "users" || name == "roles";
          if (!isAccess || undo || d.users.length)
            foreach (e; __traits(getMember, d, name))
              __traits(getMember, repos, name).save(copyOf(e));
        }
      }
    }
  }

  /// Entities are values; only their lists have to lose const.
  private static E copyOf(E)(const E e) @trusted {
    return cast(E) e;
  }
}
