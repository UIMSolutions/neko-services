/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Helpers shared by the interactors: the policy, auditing, references and
/// the generic resource interactor (create / PATCH / get / list / delete
/// with validation, immutable attributes, scope checks and audit entries).
module uim.platform.translation.application.services.interactor;

import std.traits : FieldNameTuple;
import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

/// API name of an input member ("version_" → "version": D keywords).
string apiName(string member) pure {
  return member.length > 1 && member[$ - 1] == '_' ? member[0 .. $ - 1] : member;
}

/// Return the entity or throw notFound (term: catalog term key).
T required(T)(T entity, string term, lazy string id) {
  if (entity.isNull)
    throw TranslationException.notFound(term, id);
  return entity;
}

/// One more than the highest number among ids.
string nextNumber(const string[] ids) {
  long highest;
  foreach (id; ids)
    if (id.length > 0 && id.length < 16 && id.all!(c => c >= '0' && c <= '9'))
      highest = max(highest, id.to!long);
  return (highest + 1).to!string;
}

/// Initialise id, tenant and audit fields of a new entity.
void stampCreated(E, TId)(ref E entity, TenantId tenantId, UserId actor, string id, long now) {
  if (tenantId.isNull)
    throw TranslationException.invalid("error.required", "@field.tenant");
  entity.id = TId(id);
  entity.tenantId = tenantId;
  entity.createdAt = now;
  entity.updatedAt = entity.createdAt;
  entity.createdBy = actor;
  entity.updatedBy = actor;
}

/// Refresh the audit fields of a changed entity.
void stampUpdated(E)(ref E entity, UserId actor, long now) {
  entity.updatedAt = now;
  entity.updatedBy = actor;
}

/// Base class of all interactors: repositories, clock, audit trail, unit of work and policy.
abstract class TranslationInteractor {
  protected TranslationRepositories repos;
  protected IClock clock;
  protected IAuditTrail audit;
  protected ITranslationUnitOfWork unitOfWork;
  protected TranslationPolicy policy;
  private long lastTime; /// strictly increasing creation times keep lists in order

  this(TranslationRepositories repos, IClock clock, IAuditTrail audit, ITranslationUnitOfWork unitOfWork, TranslationPolicy policy) {
    this.repos = repos;
    this.clock = clock;
    this.audit = audit !is null ? audit : new NullAuditTrail;
    this.unitOfWork = unitOfWork !is null ? unitOfWork : new ImmediateTranslationUnitOfWork;
    this.policy = policy;
  }

  protected long now() {
    return clock.now();
  }

  /// A creation time after the previous one of this interactor (stable order).
  protected long nextTime() {
    auto at = now;
    if (at <= lastTime)
      at = lastTime + 1;
    lastTime = at;
    return at;
  }

  protected void emit(string type, TenantId t, UserId actor, string subject, AuditData data = null) {
    audit.record(type, t, actor, subject, data);
  }

  protected void batch(scope void delegate() @safe work) {
    unitOfWork.batch(work);
  }

  /// The policy of the service with the own settings of the tenant.
  protected TranslationPolicy policyOf(TenantId t) {
    return repos.settingsOf(t).applyTo(policy);
  }

  // ── multi tenancy ──────────────────────────────────────────────────────

  /// The registry entry of a tenant (TenantEntry.init if not registered).
  protected TenantEntry tenantEntryOf(TenantId t) {
    if (t.value == policy.providerTenant)
      return TenantEntry.init;
    return repos.tenants.findById(TenantId(policy.providerTenant), TenantEntryId(t.value));
  }

  /// The quotas of a tenant (unregistered tenants are unlimited).
  protected TenantQuota tenantQuotaOf(TenantId t) {
    auto e = tenantEntryOf(t);
    return e.isNull ? TenantQuota.init : e.quota;
  }
}

/// Generic interactor of a maintained resource. Subclasses map the input
/// onto the entity (fromInput/toInput), decide visibility and authorize
/// writes by the data (owner, state).
abstract class ResourceInteractor(TEntity, TId, TInput) : TranslationInteractor, IManageResource!(TEntity, TId, TInput) {
  this(TranslationRepositories repos, IClock clock, IAuditTrail audit, ITranslationUnitOfWork unitOfWork, TranslationPolicy policy) {
    super(repos, clock, audit, unitOfWork, policy);
  }

  protected abstract IEntityRepository!(TEntity, TId) store();
  /// Catalog term of the resource ("role", "tenant"; messages)
  protected abstract string term();
  /// "role" (audit entries)
  protected abstract string eventPrefix();
  protected abstract TInput toInput(const TEntity e);
  /// Map (parse, check references); creating = false for updates.
  protected abstract void fromInput(TenantId t, ref TEntity e, TInput input, bool creating, const Caller caller);

  /// Input members that cannot change after creation.
  protected string[] immutableAttributes() {
    return null;
  }

  /// May the caller see the entity (default: yes)?
  protected bool visible(const TEntity e, const Caller caller) {
    return true;
  }

  /// The scope that creates, changes and deletes.
  protected abstract string requiredScope();

  /// May the caller create, change or delete the entity? Throws forbidden /
  /// ruleViolation (default: the write scope).
  protected void authorizeWrite(TenantId t, const TEntity e, const Caller caller) {
    caller.require(requiredScope);
  }

  /// Validation of the entity (default: e.validate()).
  protected void check(TenantId t, const TEntity e) {
    static if (__traits(compiles, e.validate()))
      e.validate();
  }

  /// Checks after mapping and validation, before saving (cross-entity rules).
  protected void beforeSave(TenantId t, ref TEntity e, bool creating, const string[] changed, const Caller caller) {
  }

  /// Follow-up writes of a new entity (inside the batch of the creation).
  protected void afterCreate(TenantId t, ref TEntity e, const Caller caller) {
  }

  /// Reference checks and cascades (inside the batch of the removal);
  /// returns the audit data of the removal (e.g. cascaded counts).
  protected AuditData beforeRemove(TenantId t, const TEntity e, const Caller caller) {
    return null;
  }

  /// What the audit entries tell about the entity: its name.
  protected AuditData auditData(const TEntity e) {
    AuditData j;
    static if (is(typeof(e.name) : string))
      j["name"] = e.name;
    return j;
  }

  TEntity create(CreateCommand!TInput c) {
    auto id = idOrNew(c.id, "id");
    if (store.existsById(c.tenantId, TId(id)))
      throw TranslationException.exists(term, id);
    TInput input;
    c.input.applyTo(input);
    TEntity e;
    stampCreated!(TEntity, TId)(e, c.tenantId, c.caller.user, id, nextTime);
    fromInput(c.tenantId, e, input, true, c.caller);
    authorizeWrite(c.tenantId, e, c.caller);
    check(c.tenantId, e);
    beforeSave(c.tenantId, e, true, c.input.fields, c.caller);
    batch(() {
      store.save(e);
      afterCreate(c.tenantId, e, c.caller);
    });
    emit(eventPrefix ~ ".created", c.tenantId, c.caller.user, id, auditData(e));
    return e;
  }

  TEntity update(UpdateCommand!TInput c) @trusted {
    auto e = get(c.tenantId, TId(c.id), c.caller);
    authorizeWrite(c.tenantId, e, c.caller);
    auto before = toInput(e);
    auto after = before;
    c.changes.applyTo(after);
    auto fixed = immutableAttributes;
    string[] changed;
    static foreach (name; FieldNameTuple!TInput) {
      if (__traits(getMember, after, name) != __traits(getMember, before, name)) {
        if (fixed.canFind(name))
          throw TranslationException.invalid("error.immutable", apiName(name), c.id);
        changed ~= name;
      }
    }
    fromInput(c.tenantId, e, after, false, c.caller);
    authorizeWrite(c.tenantId, e, c.caller);
    check(c.tenantId, e);
    beforeSave(c.tenantId, e, false, changed, c.caller);
    stampUpdated(e, c.caller.user, now);
    store.save(e);
    auto data = auditData(e);
    data["fields"] = changed.map!apiName.join(",");
    emit(eventPrefix ~ ".updated", c.tenantId, c.caller.user, c.id, data);
    return e;
  }

  TEntity get(TenantId t, TId id, const Caller caller) {
    auto e = store.findById(t, id);
    if (e.isNull || !visible(e, caller))
      throw TranslationException.notFound(term, id.value);
    return e;
  }

  TEntity[] list(TenantId t, const Caller caller) {
    return store.findAll(t).filter!(e => visible(e, caller)).array;
  }

  void remove(TenantId t, TId id, const Caller caller) @trusted {
    auto e = get(t, id, caller);
    authorizeWrite(t, e, caller);
    AuditData data;
    batch(() {
      data = beforeRemove(t, e, caller);
      store.removeById(t, id);
    });
    foreach (key, value; auditData(e))
      data[key] = value;
    emit(eventPrefix ~ ".deleted", t, caller.user, id.value, data);
  }
}

///
unittest {
  assert(nextNumber([]) == "1" && nextNumber(["a", "12", "7", "9x"]) == "13");
  assert(apiName("version_") == "version" && apiName("name") == "name");
}
