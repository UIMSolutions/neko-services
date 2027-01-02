/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Type-safe service configuration.
///
/// Precedence (lowest → highest):
///   1. compiled defaults (this struct)
///   2. config file  (MON_CONFIG_FILE or config/default.json)
///   3. environment variables (MON_*, PORT)
///   4. VCAP_SERVICES — credentials of the user-provided service named/tagged
///      "monitoring-config" and of the bound "xsuaa" instance
module neko.monitoring.infrastructure.configuration.config;

import std.algorithm : canFind, filter, map;
import std.array : array, split;
import std.conv : to;
import std.file : exists, readText, thisExePath;
import std.path : buildPath, dirName;
import std.process : environment;
import std.string : strip;
import vibe.data.json;

@safe:

struct XsuaaConfig {
  /// verify XSUAA tokens forwarded by the approuter (RS256)
  bool enabled;
  string verificationKey;
  string xsappname;
  string clientId;
  string uaaDomain;
}

struct MonitoringConfig {
  string serviceName = "NEKO Cloud Monitoring Service";
  string host = "0.0.0.0";
  ushort port = 8093;
  /// vibe.d log level: debug | info | warn | error
  string logLevel = "info";
  bool accessLog = false;

  /// "memory" (volatile) or "file" (JSON snapshots in dataDir)
  string storage = "file";
  string dataDir = "data";
  int snapshotIntervalSeconds = 15;

  string defaultTenant = "default";
  string apiPath = "/api/v1";
  string odataPath = "/odata/v4/monitoring";
  /// Serve the Fiori app from this directory (local development; "" = off).
  string frontendDir = "../frontend";
  /// Allowed CORS origins (e.g. "http://localhost:8080" for `ui5 serve`).
  string[] corsOrigins;

  // ── metrics, checks, alerts ────────────────────────────────────────────
  /// Ring-buffer size of metric data points per tenant (oldest are dropped).
  size_t maxMetricPointsPerTenant = 200_000;
  /// Results kept per health check (oldest are dropped).
  size_t maxResultsPerCheck = 500;
  size_t maxBatchSize = 1_000;
  int metricRetentionDays = 7;
  int checkResultRetentionDays = 7;
  /// Resolved alerts older than this are purged.
  int alertRetentionDays = 30;
  /// Run retention every N minutes (0 = off).
  int retentionIntervalMinutes = 60;
  /// Evaluate all alert rules every N seconds (0 = only on metric push).
  int evaluationIntervalSeconds = 60;
  /// Scheduler tick for active HTTP probes (0 = no active probing).
  int probeIntervalSeconds = 10;
  int probeTimeoutSeconds = 10;
  /// Host names active probes may contact (empty = any). Restricts SSRF.
  string[] probeAllowedHosts;

  // ── security ───────────────────────────────────────────────────────────
  /// "jwt" (default; bearer token required) or "none" (development only:
  /// every request acts as an admin of the X-Tenant-Id tenant)
  string authMode = "jwt";
  /// HS256 signing secret (≥ 32 chars). Empty → random per process start.
  string jwtSecret;
  string jwtIssuer = "neko-monitoring";
  string jwtAudience = "neko-monitoring";
  long accessTokenTtlSeconds = 900;
  long refreshTokenTtlSeconds = 28_800;
  uint passwordIterations = 210_000;
  /// Initial administrator, created when the default tenant has no users.
  string adminUser = "admin";
  /// Empty → a random password is generated and printed once.
  string adminPassword;
  XsuaaConfig xsuaa;

  /// Where the values came from (diagnostics).
  string[] sources = ["defaults"];

  bool usesFileStorage() const {
    return storage == "file";
  }

  bool authDisabled() const {
    return authMode == "none";
  }

  /// Apply a flat JSON object of settings (keys as in config/default.json).
  void apply(Json v, string source) @trusted {
    if (v.type != Json.Type.object)
      return;
    str(v, "serviceName", serviceName);
    str(v, "host", host);
    num(v, "port", port);
    str(v, "logLevel", logLevel);
    flag(v, "accessLog", accessLog);
    str(v, "storage", storage);
    str(v, "dataDir", dataDir);
    num(v, "snapshotIntervalSeconds", snapshotIntervalSeconds);
    str(v, "defaultTenant", defaultTenant);
    str(v, "apiPath", apiPath);
    str(v, "odataPath", odataPath);
    str(v, "frontendDir", frontendDir);
    list(v, "corsOrigins", corsOrigins);
    num(v, "maxMetricPointsPerTenant", maxMetricPointsPerTenant);
    num(v, "maxResultsPerCheck", maxResultsPerCheck);
    num(v, "maxBatchSize", maxBatchSize);
    num(v, "metricRetentionDays", metricRetentionDays);
    num(v, "checkResultRetentionDays", checkResultRetentionDays);
    num(v, "alertRetentionDays", alertRetentionDays);
    num(v, "retentionIntervalMinutes", retentionIntervalMinutes);
    num(v, "evaluationIntervalSeconds", evaluationIntervalSeconds);
    num(v, "probeIntervalSeconds", probeIntervalSeconds);
    num(v, "probeTimeoutSeconds", probeTimeoutSeconds);
    list(v, "probeAllowedHosts", probeAllowedHosts);
    str(v, "authMode", authMode);
    str(v, "jwtSecret", jwtSecret);
    str(v, "jwtIssuer", jwtIssuer);
    str(v, "jwtAudience", jwtAudience);
    num(v, "accessTokenTtlSeconds", accessTokenTtlSeconds);
    num(v, "refreshTokenTtlSeconds", refreshTokenTtlSeconds);
    num(v, "passwordIterations", passwordIterations);
    str(v, "adminUser", adminUser);
    str(v, "adminPassword", adminPassword);
    flag(v, "xsuaaEnabled", xsuaa.enabled);
    str(v, "xsuaaVerificationKey", xsuaa.verificationKey);
    str(v, "xsuaaXsappname", xsuaa.xsappname);
    str(v, "xsuaaClientId", xsuaa.clientId);
    sources ~= source;
  }

  /// Problems that prevent a safe start (empty = ok).
  string[] problems() const {
    string[] errors;
    if (!["jwt", "none"].canFind(authMode))
      errors ~= "authMode must be 'jwt' or 'none'";
    if (!["memory", "file"].canFind(storage))
      errors ~= "storage must be 'memory' or 'file'";
    if (jwtSecret.length > 0 && jwtSecret.length < 32)
      errors ~= "jwtSecret must have at least 32 characters";
    if (accessTokenTtlSeconds < 60 || accessTokenTtlSeconds > 86_400)
      errors ~= "accessTokenTtlSeconds must be between 60 and 86400";
    if (refreshTokenTtlSeconds < accessTokenTtlSeconds)
      errors ~= "refreshTokenTtlSeconds must not be shorter than accessTokenTtlSeconds";
    if (xsuaa.enabled && xsuaa.verificationKey.length == 0)
      errors ~= "XSUAA is enabled but no verification key is configured";
    if (metricRetentionDays < 1 || checkResultRetentionDays < 1 || alertRetentionDays < 1)
      errors ~= "retention days must be at least 1";
    if (probeTimeoutSeconds < 1 || probeTimeoutSeconds > 120)
      errors ~= "probeTimeoutSeconds must be between 1 and 120";
    return errors;
  }

  /// Settings without secrets (for /health and logging).
  Json toPublicJson() const @trusted {
    auto j = Json.emptyObject;
    j["serviceName"] = serviceName;
    j["storage"] = storage;
    j["authMode"] = authMode;
    j["xsuaa"] = xsuaa.enabled;
    j["odataPath"] = odataPath;
    j["apiPath"] = apiPath;
    j["defaultTenant"] = defaultTenant;
    j["activeProbes"] = probeIntervalSeconds > 0;
    j["sources"] = Json(sources.map!(s => Json(s)).array);
    return j;
  }
}

/// Load configuration with the documented precedence.
MonitoringConfig loadConfig() @trusted {
  import vibe.core.log : logWarn;

  MonitoringConfig config;

  auto file = locateConfigFile();
  if (file.length > 0) {
    try
      config.apply(parseJsonString(readText(file)), file);
    catch (Exception e)
      logWarn("monitoring: ignoring config file %s: %s", file, e.msg);
  }

  auto env = Json.emptyObject;
  void fromEnv(string variable, string key) {
    auto value = environment.get(variable, "");
    if (value.length > 0)
      env[key] = value;
  }
  static immutable string[2][] mapping = [
    ["MON_SERVICE_NAME", "serviceName"], ["MON_HOST", "host"], ["MON_PORT", "port"], ["PORT", "port"],
    ["MON_LOG_LEVEL", "logLevel"], ["MON_ACCESS_LOG", "accessLog"], ["MON_STORAGE", "storage"],
    ["MON_DATA_DIR", "dataDir"], ["MON_SNAPSHOT_INTERVAL", "snapshotIntervalSeconds"],
    ["MON_DEFAULT_TENANT", "defaultTenant"], ["MON_ODATA_PATH", "odataPath"],
    ["MON_FRONTEND_DIR", "frontendDir"], ["MON_CORS_ORIGINS", "corsOrigins"],
    ["MON_MAX_METRIC_POINTS", "maxMetricPointsPerTenant"], ["MON_MAX_RESULTS_PER_CHECK", "maxResultsPerCheck"],
    ["MON_MAX_BATCH_SIZE", "maxBatchSize"], ["MON_METRIC_RETENTION_DAYS", "metricRetentionDays"],
    ["MON_CHECK_RESULT_RETENTION_DAYS", "checkResultRetentionDays"], ["MON_ALERT_RETENTION_DAYS", "alertRetentionDays"],
    ["MON_RETENTION_INTERVAL", "retentionIntervalMinutes"], ["MON_EVALUATION_INTERVAL", "evaluationIntervalSeconds"],
    ["MON_PROBE_INTERVAL", "probeIntervalSeconds"], ["MON_PROBE_TIMEOUT", "probeTimeoutSeconds"],
    ["MON_PROBE_ALLOWED_HOSTS", "probeAllowedHosts"],
    ["MON_AUTH_MODE", "authMode"], ["MON_JWT_SECRET", "jwtSecret"], ["MON_JWT_ISSUER", "jwtIssuer"],
    ["MON_JWT_AUDIENCE", "jwtAudience"], ["MON_ACCESS_TOKEN_TTL", "accessTokenTtlSeconds"],
    ["MON_REFRESH_TOKEN_TTL", "refreshTokenTtlSeconds"], ["MON_PASSWORD_ITERATIONS", "passwordIterations"],
    ["MON_ADMIN_USER", "adminUser"], ["MON_ADMIN_PASSWORD", "adminPassword"],
    ["MON_XSUAA_ENABLED", "xsuaaEnabled"], ["MON_XSUAA_VERIFICATION_KEY", "xsuaaVerificationKey"],
  ];
  foreach (m; mapping)
    fromEnv(m[0], m[1]);
  try {
    if (env.length > 0)
      config.apply(env, "environment");
  } catch (Exception e)
    logWarn("monitoring: invalid environment configuration: %s", e.msg);

  auto vcap = environment.get("VCAP_SERVICES", "");
  if (vcap.length > 0) {
    try
      applyVcapServices(config, parseJsonString(vcap));
    catch (Exception e)
      logWarn("monitoring: cannot parse VCAP_SERVICES: %s", e.msg);
  }
  return config;
}

/// Apply bound services: "monitoring-config" (user-provided) and "xsuaa".
void applyVcapServices(ref MonitoringConfig config, Json vcap) @trusted {
  auto settings = findServiceCredentials(vcap, "monitoring-config");
  if (settings.type == Json.Type.object)
    config.apply(settings, "VCAP_SERVICES:monitoring-config");

  auto uaa = findServiceCredentials(vcap, "xsuaa");
  if (uaa.type == Json.Type.object) {
    config.xsuaa.enabled = true;
    config.xsuaa.verificationKey = uaa["verificationkey"].opt!string(config.xsuaa.verificationKey);
    config.xsuaa.xsappname = uaa["xsappname"].opt!string(config.xsuaa.xsappname);
    config.xsuaa.clientId = uaa["clientid"].opt!string(config.xsuaa.clientId);
    config.xsuaa.uaaDomain = uaa["uaadomain"].opt!string("");
    config.sources ~= "VCAP_SERVICES:xsuaa";
  }
}

/// Credentials of a bound service by label, instance name, binding name or tag.
Json findServiceCredentials(Json vcap, string nameOrTag) @trusted {
  if (vcap.type != Json.Type.object)
    return Json.undefined;
  foreach (string label, instances; vcap) {
    if (instances.type != Json.Type.array)
      continue;
    foreach (instance; instances) {
      bool tagged;
      if (instance["tags"].type == Json.Type.array)
        foreach (t; instance["tags"])
          tagged = tagged || (t.type == Json.Type.string && t.get!string == nameOrTag);
      if (label == nameOrTag || tagged || instance["name"].opt!string("") == nameOrTag
          || instance["binding_name"].opt!string("") == nameOrTag)
        if (instance["credentials"].type == Json.Type.object)
          return instance["credentials"];
    }
  }
  return Json.undefined;
}

private string locateConfigFile() @trusted {
  auto explicit = environment.get("MON_CONFIG_FILE", "");
  if (explicit.length > 0)
    return explicit.exists ? explicit : "";
  string[] candidates = [buildPath("config", "default.json"), buildPath("backend", "config", "default.json")];
  try
    candidates ~= buildPath(thisExePath.dirName, "..", "config", "default.json");
  catch (Exception) {
  }
  foreach (c; candidates)
    if (c.exists)
      return c;
  return "";
}

// ── typed field readers (accept JSON values and strings from env) ──────────

private void str(Json v, string key, ref string target) @trusted {
  auto x = v[key];
  if (x.type == Json.Type.string)
    target = x.get!string;
}

private void flag(Json v, string key, ref bool target) @trusted {
  auto x = v[key];
  if (x.type == Json.Type.bool_)
    target = x.get!bool;
  else if (x.type == Json.Type.string)
    target = ["1", "true", "yes", "on"].canFind(x.get!string);
}

private void num(T)(Json v, string key, ref T target) @trusted {
  auto x = v[key];
  if (x.type == Json.Type.int_)
    target = x.get!long.to!T;
  else if (x.type == Json.Type.string && x.get!string.strip.length > 0)
    target = x.get!string.strip.to!T;
}

private void list(Json v, string key, ref string[] target) @trusted {
  auto x = v[key];
  if (x.type == Json.Type.array)
    target = x.byValue.filter!(e => e.type == Json.Type.string).map!(e => e.get!string).array;
  else if (x.type == Json.Type.string)
    target = x.get!string.split(",").map!(s => s.strip).filter!(s => s.length > 0).array;
}

///
unittest {
  MonitoringConfig cfg;
  cfg.apply(parseJsonString(`{"port": 9000, "storage": "memory", "corsOrigins": "http://a, http://b",
    "accessLog": "true", "probeAllowedHosts": ["svc.internal"]}`), "test");
  assert(cfg.port == 9000 && !cfg.usesFileStorage && cfg.accessLog);
  assert(cfg.corsOrigins == ["http://a", "http://b"] && cfg.probeAllowedHosts == ["svc.internal"]);
  assert(cfg.problems.length == 0);

  auto vcap = parseJsonString(`{
    "user-provided": [{"name": "monitoring-config", "credentials": {"port": "9100", "authMode": "jwt"}}],
    "xsuaa": [{"name": "monitoring-xsuaa", "tags": ["xsuaa"], "credentials": {
      "verificationkey": "-----BEGIN PUBLIC KEY-----x", "xsappname": "neko-monitoring!t1", "clientid": "sb-neko-monitoring!t1"}}]
  }`);
  applyVcapServices(cfg, vcap);
  assert(cfg.port == 9100);
  assert(cfg.xsuaa.enabled && cfg.xsuaa.xsappname == "neko-monitoring!t1" && cfg.xsuaa.clientId == "sb-neko-monitoring!t1");

  cfg.jwtSecret = "short";
  assert(cfg.problems.length == 1);
}
