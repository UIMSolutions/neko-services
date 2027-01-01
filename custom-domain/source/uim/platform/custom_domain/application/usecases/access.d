/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Identity and access management: the built-in login (authMode "jwt"),
/// the own profile, user administration and roles.
///
/// Credentials are checked against salted PBKDF2 hashes; unknown users and
/// wrong passwords give the same answer (and take the same time). Too many
/// failed logins lock the account temporarily. A user's scopes are the
/// union of the scopes of the assigned roles. There is always at least one
/// unlocked user with the Admin scope: the last one can neither be deleted,
/// locked nor lose it — also not by changing or deleting a role.
module uim.platform.custom_domain.application.usecases.access;

import uim.platform.custom_domain.application;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

class AccessUseCase : CustomDomainInteractor, IAuthenticate, IManageUsers {
  protected IPasswordHasher hasher;
  protected ITokenIssuer issuer;
  protected string dummyHash; /// verified for unknown users (equal timing)

  this(CustomDomainRepositories repos, IClock clock, IAuditTrail audit, ICustomDomainUnitOfWork unitOfWork, CustomDomainPolicy policy,
    IPasswordHasher hasher, ITokenIssuer issuer) {
    super(repos, clock, audit, unitOfWork, policy);
    this.hasher = hasher;
    this.issuer = issuer;
  }

  // ── IAuthenticate ────────────────────────────────────────────────────────

  LoginResult login(LoginRequest r) {
    if (issuer is null)
      throw CustomDomainException.ruleViolation("auth.loginDisabled");
    auto name = r.username.strip;
    auto entry = tenantEntryOf(r.tenantId);
    if (!entry.isNull && !entry.isActive) {
      emit("login.failed", r.tenantId, UserId(name.length <= maxIdLength ? name : name[0 .. maxIdLength]),
        r.tenantId.value, ["reason": "tenant suspended"]);
      throw CustomDomainException.unauthorized("auth.tenantSuspended", r.tenantId.value);
    }
    auto user = isValidId(name) ? repos.users.findById(r.tenantId, UserAccountId(name)) : UserAccount.init;
    auto at = now;
    auto who = UserId(name.length <= maxIdLength ? name : name[0 .. maxIdLength]);
    if (user.isNull) {
      if (dummyHash.length == 0)
        dummyHash = hasher.hash("dummy password for timing");
      hasher.verify(r.password, dummyHash);
      emit("login.failed", r.tenantId, who, who.value, ["reason": "unknown user"]);
      throw CustomDomainException.unauthorized("auth.invalidCredentials");
    }
    if (user.isLockedAt(at)) {
      emit("login.failed", r.tenantId, who, who.value, ["reason": "locked"]);
      throw CustomDomainException.unauthorized("auth.locked");
    }
    if (!hasher.verify(r.password, user.passwordHash)) {
      user.recordFailure(at, policy.maxFailedLogins, policy.lockSeconds);
      repos.users.save(user);
      auto locked = user.isLockedAt(at);
      emit(locked ? "login.locked" : "login.failed", r.tenantId, who, who.value, ["reason": "password"]);
      throw CustomDomainException.unauthorized("auth.invalidCredentials");
    }
    auto scopes = scopesOf(r.tenantId, user);
    if (scopes.length == 0) {
      emit("login.failed", r.tenantId, who, who.value, ["reason": "no scopes"]);
      throw CustomDomainException.unauthorized("auth.noScopes");
    }
    user.recordSuccess(at);
    if (hasher.needsRehash(user.passwordHash))
      user.passwordHash = hasher.hash(r.password);
    repos.users.save(user);
    LoginResult result;
    result.user = user;
    result.scopes = scopes;
    result.token = issuer.issue(r.tenantId, user, scopes);
    emit("login.succeeded", r.tenantId, who, who.value);
    return result;
  }

  void changePassword(ChangePasswordRequest r) {
    auto user = repos.users.findById(r.tenantId, UserAccountId(r.actor.value));
    if (user.isNull || !hasher.verify(r.currentPassword, user.passwordHash)) {
      emit("password.failed", r.tenantId, r.actor, r.actor.value);
      throw CustomDomainException.unauthorized("auth.wrongPassword");
    }
    if (r.newPassword == r.currentPassword)
      throw CustomDomainException.invalid("auth.samePassword");
    requirePasswordStrength(r.newPassword, policy.minPasswordLength);
    user.passwordHash = hasher.hash(r.newPassword);
    stampUpdated(user, r.actor, now);
    repos.users.save(user);
    emit("password.changed", r.tenantId, r.actor, user.id.value);
  }

  UserAccount updateProfile(UpdateProfileRequest r) {
    auto u = getUser(r.tenantId, UserAccountId(r.actor.value));
    r.displayName.applyTo(u.displayName);
    if (r.email.isSet)
      u.email = r.email.value.strip;
    if (r.language.isSet)
      u.language = r.language.value.strip.toLower;
    u.validate();
    stampUpdated(u, r.actor, now);
    repos.users.save(u);
    emit("user.profileUpdated", r.tenantId, r.actor, u.id.value);
    return u;
  }

  // ── IManageUsers ─────────────────────────────────────────────────────────

  UserAccount createUser(CreateUserRequest r) {
    auto id = r.id.strip;
    requireId(id, "userName");
    if (repos.users.existsById(r.tenantId, UserAccountId(id)))
      throw CustomDomainException.exists("user", id);
    auto quota = tenantQuotaOf(r.tenantId);
    if (TenantQuota.exceeded(quota.users, repos.users.countAll(r.tenantId)))
      throw CustomDomainException.ruleViolation("rule.quotaUsers", r.tenantId.value, quota.users.to!string);
    requirePasswordStrength(r.password, policy.minPasswordLength);
    UserAccount u;
    stampCreated!(UserAccount, UserAccountId)(u, r.tenantId, r.actor, id, nextTime);
    u.displayName = r.displayName.strip.length ? r.displayName.strip : id;
    u.email = r.email.strip;
    u.language = r.language.strip.length ? r.language.strip.toLower : repos.settingsOf(r.tenantId).defaultLanguage;
    if (u.language.length == 0)
      u.language = policy.defaultLanguage;
    u.passwordHash = hasher.hash(r.password);
    u.roles = knownRoles(r.tenantId, r.roles.length ? r.roles : [defaultUserRole]);
    u.locked = r.locked;
    u.validate();
    repos.users.save(u);
    emit("user.created", r.tenantId, r.actor, id, ["roles": u.roles.join(" ")]);
    return u;
  }

  UserAccount updateUser(UpdateUserRequest r) {
    auto u = getUser(r.tenantId, UserAccountId(r.id));
    auto wasAdmin = isActiveAdmin(r.tenantId, u);
    r.displayName.applyTo(u.displayName);
    if (r.email.isSet)
      u.email = r.email.value.strip;
    if (r.language.isSet)
      u.language = r.language.value.strip.toLower;
    if (r.password.isSet) {
      requirePasswordStrength(r.password.value, policy.minPasswordLength);
      u.passwordHash = hasher.hash(r.password.value);
      u.failedLogins = 0;
      u.lockedUntil = 0;
    }
    if (r.roles.isSet)
      u.roles = knownRoles(r.tenantId, r.roles.value);
    if (r.locked.isSet)
      u.locked = r.locked.value;
    if (u.locked && u.id.value == r.actor.value)
      throw CustomDomainException.ruleViolation("rule.lockSelf");
    if (wasAdmin && !isActiveAdmin(r.tenantId, u))
      requireAnotherAdmin(r.tenantId, u.id);
    u.validate();
    stampUpdated(u, r.actor, now);
    repos.users.save(u);
    string[] fields;
    foreach (name, set; [
        "displayName": r.displayName.isSet, "email": r.email.isSet, "language": r.language.isSet,
        "password": r.password.isSet, "roles": r.roles.isSet, "locked": r.locked.isSet
      ])
      if (set)
        fields ~= name;
    emit(r.locked.isSet && u.locked ? "user.locked" : "user.updated", r.tenantId, r.actor, u.id.value,
      ["fields": fields.sort.join(",")]);
    return u;
  }

  UserAccount getUser(TenantId t, UserAccountId id) {
    return required(repos.users.findById(t, id), "user", id.value);
  }

  UserAccount[] listUsers(TenantId t) {
    return repos.users.findAll(t);
  }

  string[] scopesOf(TenantId t, const UserAccount u) {
    return effectiveScopes(repos.roles.findAll(t), u.roles);
  }

  bool hasAccess(TenantId t, UserAccountId id) {
    auto u = repos.users.findById(t, id);
    return !u.isNull && !u.locked;
  }

  void deleteUser(TenantId t, UserAccountId id, UserId actor) {
    auto u = getUser(t, id);
    if (id.value == actor.value)
      throw CustomDomainException.ruleViolation("rule.deleteSelf");
    if (isActiveAdmin(t, u))
      requireAnotherAdmin(t, id);
    repos.users.removeById(t, id);
    emit("user.deleted", t, actor, id.value);
  }

  UserAccount unlockUser(TenantId t, UserAccountId id, UserId actor) {
    auto u = getUser(t, id);
    u.locked = false;
    u.lockedUntil = 0;
    u.failedLogins = 0;
    stampUpdated(u, actor, now);
    repos.users.save(u);
    emit("user.unlocked", t, actor, id.value);
    return u;
  }

  bool ensureAdministrator(TenantId t, string name, string password) {
    if (repos.users.countAll(t) > 0)
      return false;
    CreateUserRequest r;
    r.tenantId = t;
    r.actor = UserId(systemActor);
    r.id = name;
    r.displayName = "Administrator";
    r.password = password;
    r.roles = [administratorRole];
    createUser(r);
    return true;
  }

  protected string[] knownRoles(TenantId t, const string[] requested) {
    string[] roles;
    foreach (r; requested) {
      auto id = r.strip;
      if (id.length == 0 || roles.canFind(id))
        continue;
      required(repos.roles.findById(t, RoleId(id)), "role", id);
      roles ~= id;
    }
    return roles;
  }

  protected bool isActiveAdmin(TenantId t, const UserAccount u) {
    return !u.locked && scopesOf(t, u).canFind(adminScope);
  }

  protected void requireAnotherAdmin(TenantId t, UserAccountId except) {
    foreach (other; repos.users.findAll(t))
      if (other.id != except && isActiveAdmin(t, other))
        return;
    throw CustomDomainException.ruleViolation("rule.lastAdmin");
  }
}

class ManageRolesUseCase : ResourceInteractor!(Role, RoleId, RoleInput), IManageRoles {
  this(CustomDomainRepositories repos, IClock clock, IAuditTrail audit, ICustomDomainUnitOfWork unitOfWork, CustomDomainPolicy policy) {
    super(repos, clock, audit, unitOfWork, policy);
  }

  protected override IEntityRepository!(Role, RoleId) store() {
    return repos.roles;
  }

  protected override string term() {
    return "role";
  }

  protected override string eventPrefix() {
    return "role";
  }

  protected override RoleInput toInput(const Role e) {
    return RoleInput(e.name, e.description, e.scopes.dup);
  }

  protected override void fromInput(TenantId t, ref Role e, RoleInput i, bool creating, const Caller caller) {
    e.name = i.name.strip.length ? i.name.strip : e.id.value;
    e.description = i.description.strip;
    e.scopes = normalizeScopes(i.scopes);
    if (creating)
      e.builtIn = false;
  }

  protected override string requiredScope() {
    return adminScope;
  }

  protected override void beforeSave(TenantId t, ref Role e, bool creating, const string[] changed, const Caller caller) {
    if (creating || !changed.canFind("scopes"))
      return;
    if (e.builtIn && e.id.value == administratorRole && e.scopes != knownScopes)
      throw CustomDomainException.ruleViolation("rule.adminRoleScopes");
    if (!e.grants(adminScope))
      requireAdminWithout(t, e.id.value);
  }

  protected override AuditData beforeRemove(TenantId t, const Role e, const Caller caller) {
    if (e.builtIn)
      throw CustomDomainException.ruleViolation("rule.builtInRole", e.id.value);
    auto users = repos.users.findAll(t).count!(u => u.hasRole(e.id.value));
    if (users > 0)
      throw CustomDomainException.ruleViolation("rule.roleInUse", e.id.value, users.to!string);
    return null;
  }

  size_t ensureBuiltInRoles(TenantId t) {
    size_t n;
    batch(() {
      foreach (d; builtInRoleDefinitions) {
        if (repos.roles.existsById(t, RoleId(d.id)))
          continue;
        Role r;
        stampCreated!(Role, RoleId)(r, t, UserId(systemActor), d.id, nextTime);
        r.name = d.name;
        r.description = d.description;
        r.scopes = d.scopes.dup;
        r.builtIn = true;
        r.validate();
        repos.roles.save(r);
        n++;
      }
    });
    return n;
  }

  /// Some unlocked user keeps the Admin scope through another role.
  protected void requireAdminWithout(TenantId t, string roleId) {
    auto roles = repos.roles.findAll(t).filter!(r => r.id.value != roleId).array;
    foreach (u; repos.users.findAll(t))
      if (!u.locked && effectiveScopes(roles, u.roles).canFind(adminScope))
        return;
    if (repos.users.countAll(t) == 0)
      return;
    throw CustomDomainException.ruleViolation("rule.noAdminLeft", roleId);
  }
}
