/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Generic CRUD use case for configuration aggregates.
module neko.services.logging.application.usecases.resources;

import std.algorithm : map, sort;
import std.array : array;
import std.string : strip;
import std.uni : sicmp;
import neko.services.logging.domain;
import neko.services.logging.application.dtos;
import neko.services.logging.ports;

@safe:

/// Placeholder returned instead of stored secrets.
enum maskedSecret = "********";

/// Checks references of an aggregate (e.g. a rule's channel ids) before it is stored.
alias ReferenceCheck(T) = void delegate(const ref T value) @safe;

class ResourceService(T) : IResourceUseCase!T if (isTenantScoped!T) {
  private ITenantRepository!T repository;
  private string label;
  private Scope readScope;
  private Scope writeScope;
  private ReferenceCheck!T checkReferences;

  this(ITenantRepository!T repository, string label, Scope writeScope = Scope.write,
      ReferenceCheck!T checkReferences = null, Scope readScope = Scope.read) {
    this.repository = repository;
    this.label = label;
    this.writeScope = writeScope;
    this.readScope = readScope;
    this.checkReferences = checkReferences;
  }

  T[] list(const Principal principal) {
    principal.require(readScope);
    auto values = repository.findAll(principal.tenantId);
    static if (__traits(hasMember, T, "name"))
      values.sort!((a, b) => sicmp(a.name, b.name) < 0);
    return values.map!(v => present(v)).array;
  }

  T get(const Principal principal, string id) {
    principal.require(readScope);
    return present(load(principal.tenantId, id));
  }

  T create(const Principal principal, T draft) {
    principal.require(writeScope);
    auto now = nowMillis();
    draft.id = typeof(draft.id)(newId());
    draft.tenantId = principal.tenantId;
    draft.createdAt = now;
    draft.updatedAt = now;
    draft.createdBy = principal.userId;
    static if (is(T == Pipeline)) {
      draft.processedCount = 0;
      draft.droppedCount = 0;
    }
    static if (is(T == NotificationChannel)) {
      if (draft.secret == maskedSecret)
        draft.secret = "";
      draft.lastError = "";
      draft.lastDeliveryAt = 0;
    }
    return store(principal, draft);
  }

  T update(const Principal principal, string id, T replacement) {
    principal.require(writeScope);
    auto existing = load(principal.tenantId, id);
    replacement.id = existing.id;
    replacement.tenantId = existing.tenantId;
    replacement.createdAt = existing.createdAt;
    replacement.createdBy = existing.createdBy;
    replacement.updatedAt = nowMillis();
    static if (is(T == Pipeline)) {
      replacement.processedCount = existing.processedCount;
      replacement.droppedCount = existing.droppedCount;
    }
    static if (is(T == NotificationChannel)) {
      // secrets are write-only: keep the stored one unless a new value is sent
      if (replacement.secret.length == 0 || replacement.secret == maskedSecret)
        replacement.secret = existing.secret;
      replacement.lastError = existing.lastError;
      replacement.lastDeliveryAt = existing.lastDeliveryAt;
    }
    return store(principal, replacement);
  }

  void remove(const Principal principal, string id) {
    principal.require(writeScope);
    if (!repository.remove(principal.tenantId, id))
      throw new NotFoundException(label, id);
  }

  private T store(const Principal principal, T value) {
    static if (__traits(hasMember, T, "name"))
      value.name = value.name.strip;
    ensureValid(value);
    if (checkReferences !is null)
      checkReferences(value);

    static if (__traits(hasMember, T, "name")) {
      foreach (other; repository.findAll(principal.tenantId))
        if (other.id != value.id && sicmp(other.name, value.name) == 0)
          throw new ConflictException(label ~ " '" ~ value.name ~ "' already exists");
    }
    static if (__traits(hasMember, T, "isDefault")) {
      // at most one default per tenant
      if (value.isDefault)
        foreach (other; repository.findAll(principal.tenantId))
          if (other.id != value.id && other.isDefault) {
            other.isDefault = false;
            repository.save(other);
          }
    }
    repository.save(value);
    return present(value);
  }

  private T load(TenantId tenant, string id) {
    T value;
    if (!repository.tryFind(tenant, id, value))
      throw new NotFoundException(label, id);
    return value;
  }

  /// Outbound copy (secrets masked).
  private static T present(T value) {
    static if (is(T == NotificationChannel))
      if (value.secret.length > 0)
        value.secret = maskedSecret;
    return value;
  }
}
