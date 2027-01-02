/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Type-safe service configuration.
///
/// Precedence (lowest → highest):
///   1. compiled defaults (this struct)
///   2. config file  (LOG_CONFIG_FILE or config/default.json)
///   3. environment variables (LOG_*, PORT)
///   4. VCAP_SERVICES — credentials of the user-provided service named/tagged
///      "logging-config" and of the bound "xsuaa" instance
module neko.services.logging.infrastructure.configuration.config;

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

struct LoggingConfig {
  string serviceName = "NEKO Cloud Logging Service";
  string host = "0.0.0.0";
  ushort port = 8094;
  /// vibe.d log level: debug | info | warn | error
  string logLevel = "info";
  bool accessLog = false;

  /// "memory" (volatile) or "file" (JSON snapshots in dataDir)
  string storage = "file";
  string dataDir = "data";
  int snapshotIntervalSeconds = 15;

  string defaultTenant = "default";
  string apiPath = "/api/v1";
  string odataPath = "/odata/v4/logging";
  /// Serve the Fiori app from this directory (local development; "" = off).
  string frontendDir = "../frontend";
  /// Allowed CORS origins (e.g. "http://localhost:8080" for `ui5 serve`).
  string[] corsOrigins;

  size_t maxEntriesPerTenant = 100_000;
  size_t maxBatchSize = 1_000;
  int defaultRetentionDays = 30;
  /// Run retention every N minutes (0 = off).
  int retentionIntervalMinutes = 60;

  // ── security ───────────────────────────────────────────────────────────
  /// "jwt" (default; bearer token required) or "none" (development only:
  /// every request acts as an admin of the X-Tenant-Id tenant)
  string authMode = "jwt";
  /// HS256 signing secret (≥ 32 chars). Empty → random per process start.
  string jwtSecret;
  string jwtIssuer = "neko-logging";
  string jwtAudience = "neko-logging";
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
    num(v, "maxEntriesPerTenant", maxEntriesPerTenant);
    num(v, "maxBatchSize", maxBatchSize);
    num(v, "defaultRetentionDays", defaultRetentionDays);
    num(v, "retentionIntervalMinutes", retentionIntervalMinutes);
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
    j["sources"] = Json(sources.map!(s => Json(s)).array);
    return j;
  }
}

/// Load configuration with the documented precedence.
LoggingConfig loadConfig() @trusted {
  import vibe.core.log : logWarn;

  LoggingConfig config;

  auto file = locateConfigFile();
  if (file.length > 0) {
    try
      config.apply(parseJsonString(readText(file)), file);
    catch (Exception e)
      logWarn("logging: ignoring config file %s: %s", file, e.msg);
  }

  auto env = Json.emptyObject;
  void fromEnv(string variable, string key) {
    auto value = environment.get(variable, "");
    if (value.length > 0)
      env[key] = value;
  }
  static immutable string[2][] mapping = [
    ["LOG_SERVICE_NAME", "serviceName"], ["LOG_HOST", "host"], ["LOG_PORT", "port"], ["PORT", "port"],
    ["LOG_LOG_LEVEL", "logLevel"], ["LOG_ACCESS_LOG", "accessLog"], ["LOG_STORAGE", "storage"],
    ["LOG_DATA_DIR", "dataDir"], ["LOG_SNAPSHOT_INTERVAL", "snapshotIntervalSeconds"],
    ["LOG_DEFAULT_TENANT", "defaultTenant"], ["LOG_ODATA_PATH", "odataPath"],
    ["LOG_FRONTEND_DIR", "frontendDir"], ["LOG_CORS_ORIGINS", "corsOrigins"],
    ["LOG_MAX_ENTRIES_PER_TENANT", "maxEntriesPerTenant"], ["LOG_MAX_BATCH_SIZE", "maxBatchSize"],
    ["LOG_DEFAULT_RETENTION_DAYS", "defaultRetentionDays"], ["LOG_RETENTION_INTERVAL", "retentionIntervalMinutes"],
    ["LOG_AUTH_MODE", "authMode"], ["LOG_JWT_SECRET", "jwtSecret"], ["LOG_JWT_ISSUER", "jwtIssuer"],
    ["LOG_JWT_AUDIENCE", "jwtAudience"], ["LOG_ACCESS_TOKEN_TTL", "accessTokenTtlSeconds"],
    ["LOG_REFRESH_TOKEN_TTL", "refreshTokenTtlSeconds"], ["LOG_PASSWORD_ITERATIONS", "passwordIterations"],
    ["LOG_ADMIN_USER", "adminUser"], ["LOG_ADMIN_PASSWORD", "adminPassword"],
    ["LOG_XSUAA_ENABLED", "xsuaaEnabled"], ["LOG_XSUAA_VERIFICATION_KEY", "xsuaaVerificationKey"],
  ];
  foreach (m; mapping)
    fromEnv(m[0], m[1]);
  try {
    if (env.length > 0)
      config.apply(env, "environment");
  } catch (Exception e)
    logWarn("logging: invalid environment configuration: %s", e.msg);

  auto vcap = environment.get("VCAP_SERVICES", "");
  if (vcap.length > 0) {
    try
      applyVcapServices(config, parseJsonString(vcap));
    catch (Exception e)
      logWarn("logging: cannot parse VCAP_SERVICES: %s", e.msg);
  }
  return config;
}

/// Apply bound services: "logging-config" (user-provided) and "xsuaa".
void applyVcapServices(ref LoggingConfig config, Json vcap) @trusted {
  auto settings = findServiceCredentials(vcap, "logging-config");
  if (settings.type == Json.Type.object)
    config.apply(settings, "VCAP_SERVICES:logging-config");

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
  auto explicit = environment.get("LOG_CONFIG_FILE", "");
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
  LoggingConfig cfg;
  cfg.apply(parseJsonString(`{"port": 9000, "storage": "memory", "corsOrigins": "http://a, http://b", "accessLog": "true"}`), "test");
  assert(cfg.port == 9000 && !cfg.usesFileStorage && cfg.accessLog);
  assert(cfg.corsOrigins == ["http://a", "http://b"]);
  assert(cfg.problems.length == 0);

  auto vcap = parseJsonString(`{
    "user-provided": [{"name": "logging-config", "credentials": {"port": "9100", "authMode": "jwt"}}],
    "xsuaa": [{"name": "logging-xsuaa", "tags": ["xsuaa"], "credentials": {
      "verificationkey": "-----BEGIN PUBLIC KEY-----x", "xsappname": "uim-logging!t1", "clientid": "sb-uim-logging!t1"}}]
  }`);
  applyVcapServices(cfg, vcap);
  assert(cfg.port == 9100);
  assert(cfg.xsuaa.enabled && cfg.xsuaa.xsappname == "uim-logging!t1" && cfg.xsuaa.clientId == "sb-uim-logging!t1");

  cfg.jwtSecret = "short";
  assert(cfg.problems.length == 1);
}
