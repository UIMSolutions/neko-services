/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.application.usecases.access.authenticate;

import std.digest : toHexString, LetterCase;
import std.digest.sha : sha256Of;
import std.string : indexOf;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application;

@safe:

/// Logins with user name and password, and the sessions behind them.
class AuthenticateUseCase : IAuthenticateUseCase {
  enum long hnsecsPerSecond = 10_000_000L;
  enum size_t maxFailures = 5;
  enum long lockSeconds = 60;
  enum size_t maxTrackedLogins = 10_000;

  private struct Failures {
    size_t count;
    long last;
  }

  protected IAuditUserRepository users;
  protected IAuditRoleRepository roles;
  protected IAuditSessionRepository sessions;
  protected IAuditTenantRepository tenants;
  protected IPasswordHasher hasher;
  protected ITokenGenerator tokens;
  protected IWriteSecurityEventUseCase securityLog;
  protected string platformTenant;
  protected long sessionSeconds;
  private Failures[string] failures;
  private string decoyHash;

  this(IAuditUserRepository users, IAuditRoleRepository roles, IAuditSessionRepository sessions,
      IAuditTenantRepository tenants, IPasswordHasher hasher, ITokenGenerator tokens,
      IWriteSecurityEventUseCase securityLog, string platformTenant, long sessionSeconds) {
    this.users = users;
    this.roles = roles;
    this.sessions = sessions;
    this.tenants = tenants;
    this.hasher = hasher;
    this.tokens = tokens;
    this.securityLog = securityLog;
    this.platformTenant = platformTenant;
    this.sessionSeconds = sessionSeconds;
  }

  LoginResult login(LoginRequest request) {
    auto key = request.tenant ~ "\0" ~ request.userName.toLower;
    ensureNotLocked(key);

    auto known = isValidTenantKey(request.tenant) && tenants.get(request.tenant).active
      && !tenants.get(request.tenant).isNull;
    auto user = known ? users.findByUserName(toId!TenantId(request.tenant), request.userName) : AuditUser.init;

    // Unknown users cost the same time as known ones, so the answer does not reveal which exist
    if (decoyHash.length == 0)
      decoyHash = hasher.hash("decoy");
    auto passwordOk = hasher.verify(request.password, user.isNull ? decoyHash : user.passwordHash);

    if (user.isNull || !passwordOk || !user.active) {
      noteFailure(key);
      if (known)
        record(request, AuditOutcome.failure, user);
      throw new AuthenticationRequiredException("Invalid tenant, user name or password");
    }
    failures.remove(key);
    removeExpired(user.tenantId);

    auto token = request.tenant ~ "." ~ tokens.newToken();
    auto session = AuditSession(user.tenantId, toId!AuditSessionId(hashOf(token)));
    session.userRef = user.id.idText;
    session.expiresAt = currentTimestamp() + sessionSeconds * hnsecsPerSecond;
    sessions.save(session);
    record(request, AuditOutcome.success, user);
    return LoginResult(token, session.expiresAt, callerOf(user, "session"));
  }

  Caller resolve(string token) {
    auto tenant = tenantOf(token);
    if (tenant.isEmpty || !isActive(tenant.idText))
      throw new AuthenticationRequiredException();
    auto session = sessions.findById(tenant, toId!AuditSessionId(hashOf(token)));
    if (session.isNull || session.expiresAt < currentTimestamp())
      throw new AuthenticationRequiredException("The session has expired");
    auto user = users.findById(tenant, toId!AuditUserId(session.userRef));
    if (user.isNull || !user.active)
      throw new AuthenticationRequiredException();
    return callerOf(user, "session");
  }

  Caller resolve(VerifiedIdentity identity) {
    if (!isValidTenantKey(identity.tenant) || identity.userId.length == 0)
      throw new AuthenticationRequiredException("The token names no valid tenant or user");
    // A tenant that the identity provider knows need not be registered here, but a switched-off one stays out
    auto registered = tenants.get(identity.tenant);
    if (!registered.isNull && !registered.active)
      throw new AuthenticationRequiredException();
    Caller caller;
    caller.tenantId = toId!TenantId(identity.tenant);
    caller.userId = toId!UserId(identity.userId);
    caller.userName = identity.userName.length ? identity.userName : identity.userId;
    caller.displayName = caller.userName;
    caller.authMethod = "jwt";
    string[] roleNames;
    foreach (scope_; identity.scopes) {
      // XSUAA scopes look like "<xsappname>.AuditAdmin"
      if (scope_ == "AuditAdmin" || scope_.endsWith(".AuditAdmin"))
        roleNames ~= AccessPolicy.administrator;
      else if (scope_ == "AuditViewer" || scope_.endsWith(".AuditViewer"))
        roleNames ~= AccessPolicy.auditor;
      else if (scope_ == "AuditWriter" || scope_.endsWith(".AuditWriter"))
        roleNames ~= AccessPolicy.writer;
    }
    caller.permissions = AccessPolicy.permissionsOf(roleNames, null);
    return caller;
  }

  void logout(string token) {
    auto tenant = tenantOf(token);
    if (!tenant.isEmpty)
      sessions.removeById(tenant, toId!AuditSessionId(hashOf(token)));
  }

  void changePassword(const Caller caller, string oldPassword, string newPassword) {
    auto user = ownUser(caller);
    if (!hasher.verify(oldPassword, user.passwordHash))
      throw new AuditValidationException("The current password is not correct");
    AccessPolicy.ensurePasswordStrength(newPassword);
    user.passwordHash = hasher.hash(newPassword);
    user.updatedAt = currentTime();
    users.update(user);
    foreach (s; sessions.findByTenant(user.tenantId))
      if (s.userRef == user.id.idText)
        sessions.remove(s);
  }

  void changeLanguage(const Caller caller, string language) {
    auto user = users.findById(caller.tenantId, toId!AuditUserId(caller.userId.idText));
    if (user.isNull)
      return; // external and local callers have no record; the cookie keeps their choice
    user.language = language;
    users.update(user);
  }

  bool hasUsers(TenantId tenantId) {
    return users.countByTenant(tenantId) > 0;
  }

  void ensureInitialAdmin(TenantId tenantId, string userName, string password) {
    if (hasUsers(tenantId))
      return;
    AccessPolicy.ensurePasswordStrength(password);
    auto admin = AuditUser(tenantId);
    admin.userName = userName;
    admin.displayName = userName;
    admin.passwordHash = hasher.hash(password);
    admin.roles = [tenantId.idText == platformTenant ? AccessPolicy.platformAdministrator
        : AccessPolicy.administrator];
    users.save(admin);
  }

  protected Caller callerOf(AuditUser user, string method) {
    Caller caller;
    caller.tenantId = user.tenantId;
    caller.userId = toId!UserId(user.id.idText);
    caller.userName = user.userName;
    caller.displayName = user.displayName.length ? user.displayName : user.userName;
    caller.language = user.language;
    caller.authMethod = method;
    caller.permissions = AccessPolicy.permissionsOf(user.roles, roles.findByTenant(user.tenantId))
      // Only the platform's own tenant can manage tenants, whatever a role says
      .filter!(p => p != Permission.tenantsManage || user.tenantId.idText == platformTenant).array;
    return caller;
  }

  private AuditUser ownUser(const Caller caller) {
    auto user = users.findById(caller.tenantId, toId!AuditUserId(caller.userId.idText));
    if (user.isNull)
      throw new RecordNotFoundException("This login has no password here");
    return user;
  }

  private bool isActive(string tenant) {
    auto t = tenants.get(tenant);
    return !t.isNull && t.active;
  }

  private void removeExpired(TenantId tenant) {
    auto now = currentTimestamp();
    foreach (s; sessions.findByTenant(tenant))
      if (s.expiresAt < now)
        sessions.remove(s);
  }

  private void ensureNotLocked(string key) {
    if (auto f = key in failures) {
      if (currentTimestamp() - f.last > lockSeconds * hnsecsPerSecond)
        failures.remove(key);
      else if (f.count >= maxFailures)
        throw new TooManyAttemptsException();
    }
  }

  private void noteFailure(string key) {
    if (failures.length >= maxTrackedLogins)
      failures = null;
    auto f = failures.get(key, Failures.init);
    failures[key] = Failures(f.count + 1, currentTimestamp());
  }

  private void record(LoginRequest request, AuditOutcome outcome, AuditUser user) {
    WriteSecurityEventRequest event;
    event.tenantId = toId!TenantId(request.tenant);
    event.userId = toId!UserId(user.id.idText);
    event.userName = request.userName;
    event.eventType = outcome == AuditOutcome.success ? "login" : "loginFailed";
    event.ipAddress = request.ipAddress;
    event.userAgent = request.userAgent;
    event.authMethod = "password";
    event.outcome = outcome;
    securityLog.writeEvent(event);
  }

  private static TenantId tenantOf(string token) {
    auto dot = token.indexOf('.');
    return dot > 0 && isValidTenantKey(token[0 .. dot]) ? toId!TenantId(token[0 .. dot]) : TenantId.init;
  }

  private static string hashOf(string token) {
    return sha256Of(token).toHexString!(LetterCase.lower).idup;
  }
}
