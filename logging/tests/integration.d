/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// End-to-end tests of the wired use cases (in-memory storage).
module integration;

import std.algorithm : canFind;
import neko.services.logging;

private Container newContainer() {
  LoggingConfig cfg;
  cfg.storage = "memory";
  cfg.passwordIterations = 1_000;
  cfg.adminPassword = "admin-pass-1";
  cfg.jwtSecret = "integration-test-secret-0123456789abcdef";
  cfg.retentionIntervalMinutes = 0;
  cfg.snapshotIntervalSeconds = 0;
  return new Container(cfg);
}

private bool throws(E)(scope void delegate() action) {
  try
    action();
  catch (E)
    return true;
  return false;
}

unittest {
  auto c = newContainer();
  auto uc = c.useCases;
  assert(c.bootstrap.adminCreated && c.bootstrap.generatedPassword.length == 0);

  // ── login ────────────────────────────────────────────────────────────
  assert(throws!AuthenticationException(() { uc.authentication.login(LoginRequest("", "admin", "wrong")); }));
  auto tokens = uc.authentication.login(LoginRequest("", "admin", "admin-pass-1"));
  assert(tokens.accessToken.length > 0 && tokens.refreshToken.length > 0);
  assert(tokens.scopes.canFind("logging.Admin"));
  auto admin = uc.authentication.authenticate(tokens.accessToken);
  assert(admin.userName == "admin" && admin.tenantId.value == "default" && admin.can(Scope.write));

  // ── users & scopes ───────────────────────────────────────────────────
  auto shipper = uc.users.create(admin, CreateUserRequest("shipper", "Log Shipper", "", "shipper-pass-1", ["ingestor"]));
  assert(shipper.scopes == ["logging.Ingest"]);
  assert(throws!ConflictException(() { uc.users.create(admin, CreateUserRequest("SHIPPER", "", "", "shipper-pass-1", ["viewer"])); }));
  assert(throws!ValidationException(() { uc.users.create(admin, CreateUserRequest("weak", "", "", "short", ["viewer"])); }));
  auto ingestor = uc.authentication.authenticate(uc.authentication.login(LoginRequest("", "shipper", "shipper-pass-1")).accessToken);
  assert(throws!AccessDeniedException(() { uc.search.search(ingestor, LogQuery.init); }));

  // ── configuration: channel, rule ─────────────────────────────────────
  NotificationChannel channel;
  channel.name = "ops mail";
  channel.channelType = ChannelType.email;
  channel.emailRecipients = ["ops@example.com"];
  channel.secret = "s3cr3t";
  auto storedChannel = uc.channels.create(admin, channel);
  assert(storedChannel.secret == maskedSecret);

  AlertRule rule;
  rule.name = "Payment failures";
  rule.condition = AlertCondition.regex;
  rule.pattern = `payment (failed|declined)`;
  rule.severity = AlertSeverity.critical;
  rule.channelIds = [storedChannel.id];
  auto storedRule = uc.alertRules.create(admin, rule);
  rule.channelIds = [NotificationChannelId("missing")];
  assert(throws!ValidationException(() { uc.alertRules.create(admin, rule); }));

  // ── ingestion triggers the alert ─────────────────────────────────────
  IngestLogRequest log;
  log.level = "error";
  log.message = "payment declined for order 42";
  log.source = "checkout";
  auto entry = uc.ingestion.ingest(ingestor, log);
  assert(!entry.id.isEmpty && entry.level == LogLevel.error);
  log.message = "payment failed again";
  uc.ingestion.ingest(ingestor, log);

  auto open = uc.alerts.list(admin, "open");
  assert(open.length == 1, "one alert, second match suppressed");
  assert(open[0].matchCount == 2 && open[0].severity == AlertSeverity.critical);
  auto acked = uc.alerts.acknowledge(admin, open[0].id.value);
  assert(acked.state == AlertState.acknowledged);
  assert(throws!ConflictException(() { uc.alerts.acknowledge(admin, open[0].id.value); }));

  // ── batch + search ───────────────────────────────────────────────────
  IngestLogRequest good, bad;
  good.message = "user logged in";
  good.level = "info";
  auto batch = uc.ingestion.ingestBatch(ingestor, [good, bad, good]);
  assert(batch.accepted == 2 && batch.rejected == 1);

  LogQuery q;
  q.text = "PAYMENT";
  assert(uc.search.search(admin, q).total == 2);
  q = LogQuery.init;
  q.minLevel = LogLevel.warning;
  assert(uc.search.search(admin, q).total == 2);
  assert(uc.overview.summary(admin).totalLogEntries == 4);

  // ── refresh rotation and reuse detection ─────────────────────────────
  auto rotated = uc.authentication.refresh(RefreshRequest(tokens.refreshToken));
  assert(rotated.refreshToken != tokens.refreshToken);
  assert(throws!AuthenticationException(() { uc.authentication.refresh(RefreshRequest(tokens.refreshToken)); }));
  // the reuse above revoked the whole token family
  assert(throws!AuthenticationException(() { uc.authentication.refresh(RefreshRequest(rotated.refreshToken)); }));

  // ── lockout after repeated failures ──────────────────────────────────
  foreach (_; 0 .. PasswordPolicy.maxFailedLogins)
    assert(throws!AuthenticationException(() { uc.authentication.login(LoginRequest("", "shipper", "nope")); }));
  assert(throws!AuthenticationException(() { uc.authentication.login(LoginRequest("", "shipper", "shipper-pass-1")); }));
  uc.users.update(admin, shipper.id, UpdateUserRequest("", "", null, "", "", true));
  uc.authentication.login(LoginRequest("", "shipper", "shipper-pass-1"));

  // ── disabling a user invalidates existing access tokens ──────────────
  uc.users.update(admin, shipper.id, UpdateUserRequest("", "", null, "false"));
  assert(throws!AuthenticationException(() { uc.authentication.authenticate(uc.authentication.login(LoginRequest("", "shipper", "shipper-pass-1")).accessToken); }));

  // ── tenant isolation ─────────────────────────────────────────────────
  Principal other = admin;
  other.tenantId = TenantId("other");
  assert(uc.search.search(other, LogQuery.init).total == 0);
  assert(throws!NotFoundException(() { uc.search.get(other, entry.id.value); }));

  // ── retention ────────────────────────────────────────────────────────
  auto report = uc.retention.enforce(admin.tenantId);
  assert(report.logsRemoved == 0 && report.logRetentionDays == 30);
}
