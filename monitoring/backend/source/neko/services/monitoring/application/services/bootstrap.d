/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// First-start initialisation: initial administrator and built-in metric definitions.
module neko.monitoring.application.services.bootstrap;

import neko.monitoring.domain;
import neko.monitoring.application.dtos;
import neko.monitoring.ports;

@safe:

struct BootstrapResult {
  bool adminCreated;
  string adminUserName;
  /// Only set when the password was generated (log it once, never store it).
  string generatedPassword;
  size_t definitionsCreated;
}

class BootstrapService {
  private IUserRepository users;
  private IMetricDefinitionRepository definitions;
  private IPasswordHasher hasher;
  private ISecretGenerator secrets;

  this(IUserRepository users, IMetricDefinitionRepository definitions, IPasswordHasher hasher, ISecretGenerator secrets) {
    this.users = users;
    this.definitions = definitions;
    this.hasher = hasher;
    this.secrets = secrets;
  }

  /// Create an administrator if the tenant has no users yet, plus the
  /// built-in metric definitions if the tenant has none.
  BootstrapResult run(TenantId tenant, string adminUserName, string adminPassword) {
    BootstrapResult result;
    auto now = nowMillis();

    if (users.count(tenant) == 0) {
      User admin;
      admin.id = UserId(newId());
      admin.tenantId = tenant;
      admin.userName = adminUserName;
      admin.displayName = "Administrator";
      admin.roles = [UserRole.admin];
      admin.createdAt = now;
      admin.updatedAt = now;
      if (adminPassword.length == 0) {
        adminPassword = secrets.randomToken(12) ~ "1a";
        result.generatedPassword = adminPassword;
      }
      admin.passwordHash = hasher.hash(adminPassword);
      users.save(admin);
      result.adminCreated = true;
      result.adminUserName = adminUserName;
    }

    if (definitions.count(tenant) == 0) {
      static immutable builtIns = [
        Builtin("cpu.usage", "CPU usage", MetricCategory.cpu, MetricUnit.percent, AggregationMethod.average),
        Builtin("memory.usage", "Memory usage", MetricCategory.memory, MetricUnit.percent, AggregationMethod.average),
        Builtin("disk.usage", "Disk usage", MetricCategory.disk, MetricUnit.percent, AggregationMethod.max),
        Builtin("http.requests", "HTTP requests", MetricCategory.requests, MetricUnit.countPerSecond, AggregationMethod.average),
        Builtin("http.response_time", "HTTP response time", MetricCategory.responseTime, MetricUnit.milliseconds, AggregationMethod.average),
        Builtin("http.error_rate", "HTTP error rate", MetricCategory.requests, MetricUnit.percent, AggregationMethod.average),
        Builtin("availability", "Availability", MetricCategory.availability, MetricUnit.percent, AggregationMethod.min),
      ];
      foreach (b; builtIns) {
        MetricDefinition d;
        d.id = MetricDefinitionId(newId());
        d.tenantId = tenant;
        d.name = b.name;
        d.displayName = b.displayName;
        d.category = b.category;
        d.unit = b.unit;
        d.aggregation = b.aggregation;
        d.isCustom = false;
        d.createdAt = now;
        d.updatedAt = now;
        definitions.save(d);
        result.definitionsCreated++;
      }
    }
    return result;
  }

  private struct Builtin {
    string name;
    string displayName;
    MetricCategory category;
    MetricUnit unit;
    AggregationMethod aggregation;
  }
}
