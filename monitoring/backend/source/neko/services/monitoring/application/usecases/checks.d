/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Health check execution and result handling.
///
/// Results come from agents (`record`) or from active HTTP probes (`runNow`,
/// `runDue`). Every result updates the check's runtime state and the derived
/// health of its resource; a transition to warning/critical raises an alert,
/// a transition back to ok resolves it.
module neko.monitoring.application.usecases.checks;

import std.algorithm : canFind, map, sort;
import std.array : array;
import std.string : indexOf, strip, toLower;
import neko.monitoring.domain;
import neko.monitoring.application.dtos;
import neko.monitoring.ports;

@safe:

class HealthCheckService : IHealthCheckUseCase {
  private IHealthCheckRepository checks;
  private IHealthCheckResultRepository resultRepo;
  private IMonitoredResourceRepository resources;
  private IAlertUseCase alerts;
  private IHttpProber prober;
  private int timeoutSeconds;
  private string[] allowedHosts;

  this(IHealthCheckRepository checks, IHealthCheckResultRepository results, IMonitoredResourceRepository resources,
      IAlertUseCase alerts, IHttpProber prober, int timeoutSeconds, string[] allowedHosts) {
    this.checks = checks;
    this.resultRepo = results;
    this.resources = resources;
    this.alerts = alerts;
    this.prober = prober;
    this.timeoutSeconds = timeoutSeconds;
    this.allowedHosts = allowedHosts.map!(h => h.strip.toLower).array;
  }

  HealthCheckResult record(const Principal principal, string checkId, RecordResultRequest request) {
    principal.require(Scope.ingest);
    auto check = load(principal.tenantId, checkId);
    if (!check.isEnabled)
      throw new ConflictException("Health check '" ~ check.name ~ "' is disabled");

    auto now = nowMillis();
    HealthCheckResult r = newResult(check, now, ResultOrigin.agent);
    r.value = request.value;
    r.message = request.message;
    r.responseTimeMs = request.responseTimeMs;
    r.httpStatusCode = request.httpStatusCode;
    r.executedAt = request.executedAt > 0 ? request.executedAt : now;
    if (request.status.strip.length > 0) {
      if (!isMember!CheckStatus(request.status.strip) || request.status.strip == cast(string) CheckStatus.disabled)
        throw new ValidationException("status must be one of: ok, unknown, warning, critical");
      r.status = parseMember!CheckStatus(request.status.strip, CheckStatus.unknown);
    } else {
      string message;
      r.status = HealthEvaluator.evaluateValue(check, r.value, "value " ~ formatValue(r.value), message);
      if (r.message.length == 0)
        r.message = message;
    }
    ensureValid(r);
    apply(check, r);
    return r;
  }

  HealthCheckResult[] results(const Principal principal, string checkId, size_t limit) {
    principal.require(Scope.read);
    auto check = load(principal.tenantId, checkId);
    return resultRepo.recent(principal.tenantId, check.id, limit == 0 ? 100 : limit);
  }

  HealthCheckResult[] recentResults(const Principal principal, size_t limit) {
    principal.require(Scope.read);
    return resultRepo.recentAll(principal.tenantId, limit == 0 ? 100 : limit);
  }

  HealthCheckResult runNow(const Principal principal, string checkId) {
    principal.require(Scope.write);
    auto check = load(principal.tenantId, checkId);
    if (!check.isProbeable)
      throw new ValidationException("Checks of type '" ~ cast(string) check.checkType
          ~ "' are push-only: an agent reports their results via POST /checks/{id}/results");
    return execute(check, nowMillis());
  }

  size_t runDue() {
    size_t n;
    auto now = nowMillis();
    foreach (tenant; checks.tenants())
      foreach (check; checks.findAll(tenant))
        if (check.isDue(now)) {
          execute(check, now);
          n++;
        }
    return n;
  }

  // ── internals ──────────────────────────────────────────────────────────

  private HealthCheckResult execute(HealthCheck check, long now) {
    HealthCheckResult r = newResult(check, now, ResultOrigin.probe);
    string message;
    if (!hostAllowed(check.url)) {
      r.status = CheckStatus.critical;
      r.message = "Target host is not in probeAllowedHosts";
    } else {
      auto outcome = prober.probe(check.httpMethod, check.url, timeoutSeconds);
      r.status = HealthEvaluator.evaluate(check, outcome, message);
      r.message = message;
      r.httpStatusCode = outcome.statusCode;
      r.responseTimeMs = outcome.responseTimeMs;
      r.value = outcome.responseTimeMs;
    }
    apply(check, r);
    return r;
  }

  /// Store the result, update check + resource, raise / resolve alerts.
  private void apply(HealthCheck check, HealthCheckResult r) {
    resultRepo.append(r);

    auto previous = check.lastStatus;
    check.lastStatus = r.status;
    check.lastMessage = r.message;
    check.lastRunAt = r.executedAt;
    check.lastResponseTimeMs = r.responseTimeMs;
    check.consecutiveFailures = HealthEvaluator.isFailing(r.status) ? check.consecutiveFailures + 1 : 0;
    check.updatedAt = r.executedAt;
    checks.save(check);

    updateResourceHealth(check.tenantId, check.resourceId, r.executedAt, r.status != CheckStatus.critical);

    if (HealthEvaluator.isFailing(r.status))
      alerts.raiseForCheck(check, r);
    else if (r.status == CheckStatus.ok && HealthEvaluator.isFailing(previous))
      alerts.resolveForCheck(check);
  }

  private void updateResourceHealth(TenantId tenant, MonitoredResourceId resourceId, long now, bool reachable) {
    MonitoredResource resource;
    if (!resources.tryFind(tenant, resourceId.value, resource))
      return;
    CheckStatus[] statuses;
    foreach (c; checks.findAll(tenant))
      if (c.resourceId == resourceId && c.isEnabled)
        statuses ~= c.lastStatus;
    auto health = HealthEvaluator.worst(statuses);
    if (health != resource.health) {
      resource.health = health;
      resource.healthChangedAt = now;
    }
    if (reachable && now > resource.lastSeenAt)
      resource.lastSeenAt = now;
    resources.save(resource);
  }

  private bool hostAllowed(string url) const {
    if (allowedHosts.length == 0)
      return true;
    auto rest = url[url.indexOf("://") + 3 .. $];
    foreach (sep; ['/', '?', '#'])
      if (rest.indexOf(sep) >= 0)
        rest = rest[0 .. rest.indexOf(sep)];
    if (rest.indexOf('@') >= 0)
      rest = rest[rest.indexOf('@') + 1 .. $];
    if (rest.length > 0 && rest[0] == '[') // IPv6 literal
      rest = rest[1 .. rest.indexOf(']') > 0 ? rest.indexOf(']') : $];
    else if (rest.indexOf(':') >= 0)
      rest = rest[0 .. rest.indexOf(':')];
    return allowedHosts.canFind(rest.toLower);
  }

  private static HealthCheckResult newResult(const ref HealthCheck check, long now, ResultOrigin origin) {
    HealthCheckResult r;
    r.id = HealthCheckResultId(newId());
    r.tenantId = check.tenantId;
    r.createdAt = now;
    r.updatedAt = now;
    r.checkId = check.id;
    r.resourceId = check.resourceId;
    r.executedAt = now;
    r.origin = origin;
    return r;
  }

  private static string formatValue(double v) {
    import std.format : format;

    return format("%g", v);
  }

  private HealthCheck load(TenantId tenant, string id) {
    HealthCheck check;
    if (!checks.tryFind(tenant, id, check))
      throw new NotFoundException("Health check", id);
    return check;
  }
}
