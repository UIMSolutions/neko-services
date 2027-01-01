/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Backup and restore (Admin).
///
/// A backup is read and checked completely before anything is replaced:
/// format and checksum, every record, the references between them,
/// quotas and that an administrator remains.
/// Restoring replaces the data of the tenant; then again
///   users and roles  stay if the backup has no users (e.g. one of the desktop)
///   audit log        only gains entries, so a restore cannot hide what happened
///   tenant registry  is part of a backup of the whole service only
module uim.platform.translation.application.usecases.backup;

import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

class ManageBackupsUseCase : TranslationInteractor, IManageBackups {
  protected IBackupFormat format;

  this(TranslationRepositories repos, IClock clock, IAuditTrail audit, ITranslationUnitOfWork unitOfWork, TranslationPolicy policy,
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
      throw TranslationException.forbidden("rule.providerOnly", policy.providerTenant);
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

  protected static TranslationException inconsistent(string detail) {
    return TranslationException.invalid("error.backupContent", detail);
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
      throw TranslationException.ruleViolation("rule.backupTenant", b.tenants.map!(d => d.tenantId.value).join(", "), t.value);

    foreach (d; b.tenants) {
      checkRecords(d, b.wholeService && d.tenantId == provider);
      foreach (e; registry.filter!(e => e.id.value == d.tenantId.value)) {
        auto q = e.quota;
        void limit(string rule, long allowed, size_t used) {
          if (allowed > 0 && used > allowed)
            throw TranslationException.ruleViolation(rule, d.tenantId.value, allowed.to!string);
        }

        limit("rule.quotaProjects", q.projects, d.projects.length);
        limit("rule.quotaTexts", q.texts, d.texts.length);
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

    bool[string] projects, names, keys;
    foreach (e; d.projects) {
      if (e.name in names)
        throw inconsistent(e.name);
      names[e.name] = true;
      projects[e.id.value] = true;
    }
    foreach (e; d.texts) {
      auto key = e.projectId.value ~ "/" ~ e.fileId.value ~ "/" ~ e.name;
      if (e.projectId.value !in projects || key in keys)
        throw inconsistent(e.name);
      keys[key] = true;
    }
    foreach (e; d.files)
      if (e.projectId.value !in projects)
        throw inconsistent(e.name);
    foreach (e; d.texts)
      if (!e.fileId.isNull && !d.files.any!(f => f.id == e.fileId))
        throw inconsistent(e.name);
    foreach (e; d.mltrFiles)
      if (!d.mltrs.any!(m => m.id == e.mltrId))
        throw inconsistent(e.name);
    // jobs are a history: their project may be gone
    foreach (r; d.roles)
      normalizeScopes(r.scopes);
    if (d.users.length && !d.users.any!(u => !u.locked && effectiveScopes(d.roles, u.roles).canFind(adminScope)))
      throw TranslationException.ruleViolation("rule.lastAdmin");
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
