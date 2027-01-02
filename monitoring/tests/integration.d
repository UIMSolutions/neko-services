/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// End-to-end tests of the wired use cases (in-memory storage, fake prober / notifier).
module integration;

import std.algorithm : canFind;
import neko.monitoring;

/// Returns scripted probe outcomes; records the requested URLs.
class FakeProber : IHttpProber {
  ProbeOutcome next = ProbeOutcome(true, 200, 12, `{"status":"UP"}`);
  string[] urls;

  ProbeOutcome probe(string method, string url, int timeoutSeconds) nothrow {
    urls ~= url;
    return next;
  }
}

class RecordingNotifier : INotifier {
  string[] delivered;

  DeliveryResult deliver(const ref NotificationChannel channel, const ref Alert alert) {
    delivered ~= channel.name ~ ":" ~ cast(string) alert.severity;
    return DeliveryResult(true, "");
  }
}

private struct Fixture {
  Container container;
  FakeProber prober;
  RecordingNotifier notifier;
}

private Fixture newFixture(string[] allowedHosts = null) {
  MonitoringConfig cfg;
  cfg.storage = "memory";
  cfg.passwordIterations = 1_000;
  cfg.adminPassword = "admin-pass-1";
  cfg.jwtSecret = "integration-test-secret-0123456789abcdef";
  cfg.probeAllowedHosts = allowedHosts;
  Fixture f;
  f.prober = new FakeProber;
  f.notifier = new RecordingNotifier;
  Overrides o;
  o.prober = f.prober;
  o.notifier = f.notifier;
  f.container = new Container(cfg, o);
  return f;
}

private bool throws(E)(scope void delegate() action) {
  try
    action();
  catch (E)
    return true;
  return false;
}

private PushMetricRequest point(string resourceId, string name, double value) {
  PushMetricRequest p;
  p.resourceId = resourceId;
  p.name = name;
  p.value = value;
  return p;
}

unittest {
  auto f = newFixture();
  auto uc = f.container.useCases;
  assert(f.container.bootstrap.adminCreated && f.container.bootstrap.generatedPassword.length == 0);
  assert(f.container.bootstrap.definitionsCreated == 7);

  // ── login & scopes ───────────────────────────────────────────────────
  assert(throws!AuthenticationException(() { uc.authentication.login(LoginRequest("", "admin", "wrong")); }));
  auto tokens = uc.authentication.login(LoginRequest("", "admin", "admin-pass-1"));
  assert(tokens.accessToken.length > 0 && tokens.refreshToken.length > 0);
  assert(tokens.scopes.canFind("monitoring.Admin"));
  auto admin = uc.authentication.authenticate(tokens.accessToken);
  assert(admin.userName == "admin" && admin.tenantId.value == "default" && admin.can(Scope.write));

  auto agentUser = uc.users.create(admin, CreateUserRequest("agent-1", "Agent", "", "agent-pass-1", ["agent"]));
  assert(agentUser.scopes == ["monitoring.Ingest"]);
  auto agentToken = uc.authentication.login(LoginRequest("", "agent-1", "agent-pass-1")).accessToken;
  auto agent = uc.authentication.authenticate(agentToken);
  assert(throws!AccessDeniedException(() { uc.dashboard.summary(agent); }));
  assert(throws!AccessDeniedException(() { uc.resources.create(agent, MonitoredResource.init); }));

  // ── configuration ────────────────────────────────────────────────────
  MonitoredResource shop;
  shop.name = "shop-backend";
  shop.resourceType = ResourceType.javaApplication;
  shop.url = "https://shop.example.com";
  shop = uc.resources.create(admin, shop);
  assert(shop.health == CheckStatus.unknown);

  NotificationChannel hook;
  hook.name = "ops hook";
  hook.channelType = ChannelType.webhook;
  hook.url = "https://hooks.example.com/ops";
  hook.secret = "s3cr3t";
  hook = uc.channels.create(admin, hook);
  assert(hook.secret == maskedSecret);

  AlertRule cpu;
  cpu.name = "CPU high";
  cpu.metricName = "cpu.usage";
  cpu.aggregation = AggregationMethod.average;
  cpu.warningThreshold = 70;
  cpu.criticalThreshold = 90;
  cpu.consecutiveBreaches = 2;
  cpu.channelIds = [hook.id];
  cpu = uc.alertRules.create(admin, cpu);
  cpu.channelIds = [NotificationChannelId("missing")];
  assert(throws!ValidationException(() { uc.alertRules.create(admin, cpu); }));

  // ── metric ingestion ─────────────────────────────────────────────────
  auto m = uc.metrics.push(agent, point(shop.id.value, "cpu.usage", 50));
  assert(m.unit == MetricUnit.percent && !m.definitionId.isEmpty, "enriched from the built-in definition");
  assert(throws!NotFoundException(() { uc.metrics.push(agent, point("nope", "cpu.usage", 1)); }));
  assert(throws!ValidationException(() { uc.metrics.push(agent, point(shop.id.value, "bad name!", 1)); }));
  assert(throws!ValidationException(() { uc.metrics.push(agent, point(shop.id.value, "cpu.usage", double.nan)); }));

  // average of [50, 100] = 75 → warning, but consecutiveBreaches = 2 → no alert yet
  uc.metrics.push(agent, point(shop.id.value, "cpu.usage", 100));
  assert(uc.alerts.list(admin, AlertFilter("active")).length == 0);
  // [50, 100, 130] → 93.3 > 90 → critical on the 2nd consecutive breach
  uc.metrics.push(agent, point(shop.id.value, "cpu.usage", 130));
  auto active = uc.alerts.list(admin, AlertFilter("active"));
  assert(active.length == 1 && active[0].severity == AlertSeverity.critical && active[0].source == AlertSource.metric);
  assert(f.notifier.delivered == ["ops hook:critical"]);
  // still breaching: same alert, more occurrences, no second notification
  uc.metrics.push(agent, point(shop.id.value, "cpu.usage", 130));
  active = uc.alerts.list(admin, AlertFilter("active"));
  assert(active.length == 1 && active[0].occurrences == 2 && f.notifier.delivered.length == 1);

  auto acked = uc.alerts.acknowledge(admin, active[0].id.value);
  assert(acked.state == AlertState.acknowledged);
  assert(throws!ConflictException(() { uc.alerts.acknowledge(admin, active[0].id.value); }));

  // batch: one bad point is reported, the others are accepted
  auto batch = uc.metrics.pushBatch(agent, [point(shop.id.value, "mem.used", 1), point("", "x", 1),
      point(shop.id.value, "mem.used", 3)]);
  assert(batch.accepted == 2 && batch.rejected == 1 && batch.errors[0].index == 1);
  auto summary = uc.metrics.summary(admin, shop.id.value, "mem.used", 0, 0);
  assert(summary.count == 2 && summary.avg == 2 && summary.max == 3 && summary.last == 3);
  assert(uc.metrics.latest(admin, shop.id.value).length == 2);

  // ── health checks: active probe ──────────────────────────────────────
  HealthCheck ping;
  ping.name = "ping";
  ping.resourceId = shop.id;
  ping.checkType = CheckType.customHttp;
  ping.url = "https://shop.example.com/health";
  ping.expectedResponseContains = "UP";
  ping.warningThreshold = 500;
  ping.criticalThreshold = 2000;
  ping.channelIds = [hook.id];
  ping = uc.checks.create(admin, ping);

  auto ok = uc.checkExecution.runNow(admin, ping.id.value);
  assert(ok.status == CheckStatus.ok && ok.origin == ResultOrigin.probe);
  assert(f.prober.urls == ["https://shop.example.com/health"]);
  assert(uc.resources.get(admin, shop.id.value).health == CheckStatus.ok);

  f.prober.next = ProbeOutcome(true, 503, 30, "maintenance");
  auto down = uc.checkExecution.runNow(admin, ping.id.value);
  assert(down.status == CheckStatus.critical);
  assert(uc.resources.get(admin, shop.id.value).health == CheckStatus.critical);
  auto checkAlerts = uc.alerts.list(admin, AlertFilter("active", "", "", "healthCheck"));
  assert(checkAlerts.length == 1 && checkAlerts[0].checkId == ping.id);
  assert(f.notifier.delivered.length == 2);

  f.prober.next = ProbeOutcome(true, 200, 20, "UP");
  uc.checkExecution.runNow(admin, ping.id.value);
  assert(uc.alerts.list(admin, AlertFilter("active", "", "", "healthCheck")).length == 0, "auto-resolved on recovery");
  assert(uc.checkExecution.results(admin, ping.id.value, 10).length == 3);

  // ── health checks: push-only (agent) ─────────────────────────────────
  HealthCheck db;
  db.name = "db connections";
  db.resourceId = shop.id;
  db.checkType = CheckType.database;
  db.warningThreshold = 80;
  db.criticalThreshold = 95;
  db = uc.checks.create(admin, db);
  assert(throws!ValidationException(() { uc.checkExecution.runNow(admin, db.id.value); }));
  RecordResultRequest rr;
  rr.value = 85;
  auto pushed = uc.checkExecution.record(agent, db.id.value, rr);
  assert(pushed.status == CheckStatus.warning && pushed.origin == ResultOrigin.agent);
  assert(uc.resources.get(admin, shop.id.value).health == CheckStatus.warning);
  rr.status = "nonsense";
  assert(throws!ValidationException(() { uc.checkExecution.record(agent, db.id.value, rr); }));

  // ── dashboard & resource page ────────────────────────────────────────
  auto d = uc.dashboard.summary(admin);
  assert(d.totalResources == 1 && d.warningResources == 1 && d.failingChecks == 1);
  assert(d.storedMetricPoints == 6 && d.metricPointsLastHour == 6 && d.totalMetricDefinitions == 7);
  assert(d.resources[0].checks == 2 && d.resources[0].activeAlerts == 2);
  auto page = uc.dashboard.resourceOverview(admin, shop.id.value);
  assert(page.checks.length == 2 && page.latestMetrics.length == 2 && page.rules.length == 1);

  // ── referential integrity ────────────────────────────────────────────
  assert(throws!ConflictException(() { uc.channels.remove(admin, hook.id.value); }));
  auto cpuDef = uc.metricDefinitions.list(admin);
  foreach (def; cpuDef)
    if (def.name == "cpu.usage")
      assert(throws!ConflictException(() { uc.metricDefinitions.remove(admin, def.id.value); }));
  HealthCheck dup = ping;
  assert(throws!ConflictException(() { uc.checks.create(admin, dup); }), "check names are unique per resource");

  // ── tenant isolation ─────────────────────────────────────────────────
  Principal other = admin;
  other.tenantId = TenantId("other");
  assert(uc.resources.list(other).length == 0);
  assert(throws!NotFoundException(() { uc.metrics.get(other, m.id.value); }));
  assert(throws!NotFoundException(() { uc.checkExecution.runNow(other, ping.id.value); }));

  // ── deleting a resource cascades ─────────────────────────────────────
  cpu.channelIds = [hook.id];
  uc.alertRules.remove(admin, cpu.id.value);
  uc.resources.remove(admin, shop.id.value);
  assert(uc.checks.list(admin).length == 0);
  assert(uc.alerts.list(admin, AlertFilter.init).length == 0);
  assert(uc.dashboard.summary(admin).storedMetricPoints == 0);

  // ── refresh rotation & reuse detection ───────────────────────────────
  auto rotated = uc.authentication.refresh(RefreshRequest(tokens.refreshToken));
  assert(rotated.refreshToken != tokens.refreshToken);
  assert(throws!AuthenticationException(() { uc.authentication.refresh(RefreshRequest(tokens.refreshToken)); }));
  assert(throws!AuthenticationException(() { uc.authentication.refresh(RefreshRequest(rotated.refreshToken)); }));

  // ── disabling a user invalidates existing access tokens ──────────────
  uc.users.update(admin, agentUser.id, UpdateUserRequest("", "", null, "false"));
  assert(throws!AuthenticationException(() { uc.authentication.authenticate(agentToken); }));
  assert(throws!AuthenticationException(() { uc.authentication.login(LoginRequest("", "agent-1", "agent-pass-1")); }));

  // ── retention ────────────────────────────────────────────────────────
  auto report = uc.retention.enforce(admin.tenantId);
  assert(report.metricsRemoved == 0);
}

/// Auto-resolve of metric alerts and the probe host allowlist.
unittest {
  auto f = newFixture(["allowed.example.com"]);
  auto uc = f.container.useCases;
  auto admin = uc.authentication.authenticate(uc.authentication.login(LoginRequest("", "admin", "admin-pass-1")).accessToken);

  MonitoredResource r;
  r.name = "api";
  r = uc.resources.create(admin, r);

  AlertRule rule;
  rule.name = "latency";
  rule.metricName = "http.response_time";
  rule.resourceId = r.id;
  rule.aggregation = AggregationMethod.last;
  rule.warningEnabled = false;
  rule.criticalThreshold = 1000;
  rule = uc.alertRules.create(admin, rule);

  uc.metrics.push(admin, point(r.id.value, "http.response_time", 1500));
  assert(uc.alerts.list(admin, AlertFilter("active")).length == 1);
  assert(uc.alerts.evaluateNow(admin) == 1, "periodic evaluation updates the active alert");
  uc.metrics.push(admin, point(r.id.value, "http.response_time", 200));
  auto all = uc.alerts.list(admin, AlertFilter.init);
  assert(all.length == 1 && all[0].state == AlertState.resolved && all[0].resolvedBy.value == "system");

  HealthCheck blocked;
  blocked.name = "internal";
  blocked.resourceId = r.id;
  blocked.url = "http://169.254.169.254/latest/meta-data";
  blocked = uc.checks.create(admin, blocked);
  auto res = uc.checkExecution.runNow(admin, blocked.id.value);
  assert(res.status == CheckStatus.critical && f.prober.urls.length == 0, "not in probeAllowedHosts: never contacted");

  HealthCheck allowed;
  allowed.name = "public";
  allowed.resourceId = r.id;
  allowed.url = "https://allowed.example.com:8443/health?x=1";
  allowed.intervalSeconds = 10;
  allowed = uc.checks.create(admin, allowed);
  assert(uc.checkExecution.runDue() == 1, "only 'public' is due ('internal' just ran via runNow)");
  assert(f.prober.urls == ["https://allowed.example.com:8443/health?x=1"]);
  assert(uc.checkExecution.runDue() == 0, "not due again before the interval elapsed");
}
