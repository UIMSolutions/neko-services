/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Type-safe service configuration.
///
/// Precedence (lowest → highest):
///   1. compiled defaults (this struct)
///   2. config file  (DMS_CONFIG_FILE or config/default.json)
///   3. environment variables (DMS_*, PORT)
///   4. VCAP_SERVICES — credentials of the user-provided service named/tagged
///      "documents-config" and of the bound "xsuaa" instance
module neko.services.documents.infrastructure.configuration.config;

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

struct DocumentsConfig {
  string serviceName = "NEKO Document Management Service";
  string host = "0.0.0.0";
  ushort port = 8094;
  /// vibe.d log level: debug | info | warn | error
  string logLevel = "info";
  bool accessLog = false;

  /// "memory" (volatile) or "file" (JSON snapshots + content files in dataDir)
  string storage = "file";
  string dataDir = "data";
  /// Version binaries ("" = <dataDir>/content).
  string contentDir;
  int snapshotIntervalSeconds = 10;

  string defaultTenant = "default";
  /// Repository created on first start ("" = none).
  string defaultRepository = "Documents";
  string apiPath = "/api/v1";
  string odataPath = "/odata/v4/documents";
  /// Serve the Fiori app from this directory (local development; "" = off).
  string frontendDir = "../frontend";
  /// Allowed CORS origins (e.g. "http://localhost:8080" for `ui5 serve`).
  string[] corsOrigins;

  // ── content ────────────────────────────────────────────────────────────
  /// Service-wide limit of one upload in bytes (repositories can only lower it).
  long maxUploadBytes = 104_857_600;
  /// Allow external / public link shares.
  bool linkSharesEnabled = true;
  /// Maximum (and default) lifetime of link shares.
  int maxLinkShareDays = 30;
  /// Expire shares / purge tokens every N minutes (0 = off).
  int maintenanceIntervalMinutes = 30;

  // ── security ───────────────────────────────────────────────────────────
  /// "jwt" (default; bearer token required) or "none" (development only:
  /// every request acts as an admin of the X-Tenant-Id tenant)
  string authMode = "jwt";
  /// HS256 signing secret (≥ 32 chars). Empty → random per process start.
  string jwtSecret;
  string jwtIssuer = "neko-documents";
  string jwtAudience = "neko-documents";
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

  string contentDirectory() const {
    return contentDir.length > 0 ? contentDir : buildPath(dataDir, "content");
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
    str(v, "contentDir", contentDir);
    num(v, "snapshotIntervalSeconds", snapshotIntervalSeconds);
    str(v, "defaultTenant", defaultTenant);
    str(v, "defaultRepository", defaultRepository);
    str(v, "apiPath", apiPath);
    str(v, "odataPath", odataPath);
    str(v, "frontendDir", frontendDir);
    list(v, "corsOrigins", corsOrigins);
    num(v, "maxUploadBytes", maxUploadBytes);
    flag(v, "linkSharesEnabled", linkSharesEnabled);
    num(v, "maxLinkShareDays", maxLinkShareDays);
    num(v, "maintenanceIntervalMinutes", maintenanceIntervalMinutes);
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
    if (maxUploadBytes < 1_024 || maxUploadBytes > 2_147_483_647)
      errors ~= "maxUploadBytes must be between 1 KiB and 2 GiB";
    if (maxLinkShareDays < 1 || maxLinkShareDays > 365)
      errors ~= "maxLinkShareDays must be between 1 and 365";
    if (passwordIterations < 1_000)
      errors ~= "passwordIterations must be at least 1000";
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
    j["maxUploadBytes"] = maxUploadBytes;
    j["linkSharesEnabled"] = linkSharesEnabled;
    j["maxLinkShareDays"] = maxLinkShareDays;
    j["sources"] = Json(sources.map!(s => Json(s)).array);
    return j;
  }
}

/// Load configuration with the documented precedence.
DocumentsConfig loadConfig() @trusted {
  import vibe.core.log : logWarn;

  DocumentsConfig config;

  auto file = locateConfigFile();
  if (file.length > 0) {
    try
      config.apply(parseJsonString(readText(file)), file);
    catch (Exception e)
      logWarn("documents: ignoring config file %s: %s", file, e.msg);
  }

  auto env = Json.emptyObject;
  static immutable string[2][] mapping = [
    ["DMS_SERVICE_NAME", "serviceName"], ["DMS_HOST", "host"], ["DMS_PORT", "port"], ["PORT", "port"],
    ["DMS_LOG_LEVEL", "logLevel"], ["DMS_ACCESS_LOG", "accessLog"], ["DMS_STORAGE", "storage"],
    ["DMS_DATA_DIR", "dataDir"], ["DMS_CONTENT_DIR", "contentDir"], ["DMS_SNAPSHOT_INTERVAL", "snapshotIntervalSeconds"],
    ["DMS_DEFAULT_TENANT", "defaultTenant"], ["DMS_DEFAULT_REPOSITORY", "defaultRepository"],
    ["DMS_ODATA_PATH", "odataPath"], ["DMS_FRONTEND_DIR", "frontendDir"], ["DMS_CORS_ORIGINS", "corsOrigins"],
    ["DMS_MAX_UPLOAD_BYTES", "maxUploadBytes"], ["DMS_LINK_SHARES", "linkSharesEnabled"],
    ["DMS_MAX_LINK_SHARE_DAYS", "maxLinkShareDays"], ["DMS_MAINTENANCE_INTERVAL", "maintenanceIntervalMinutes"],
    ["DMS_AUTH_MODE", "authMode"], ["DMS_JWT_SECRET", "jwtSecret"], ["DMS_JWT_ISSUER", "jwtIssuer"],
    ["DMS_JWT_AUDIENCE", "jwtAudience"], ["DMS_ACCESS_TOKEN_TTL", "accessTokenTtlSeconds"],
    ["DMS_REFRESH_TOKEN_TTL", "refreshTokenTtlSeconds"], ["DMS_PASSWORD_ITERATIONS", "passwordIterations"],
    ["DMS_ADMIN_USER", "adminUser"], ["DMS_ADMIN_PASSWORD", "adminPassword"],
    ["DMS_XSUAA_ENABLED", "xsuaaEnabled"], ["DMS_XSUAA_VERIFICATION_KEY", "xsuaaVerificationKey"],
  ];
  foreach (m; mapping) {
    auto value = environment.get(m[0], "");
    if (value.length > 0)
      env[m[1]] = value;
  }
  // an explicitly empty DMS_FRONTEND_DIR disables the static app (Cloud Foundry: approuter serves it)
  if ("DMS_FRONTEND_DIR" in environment && environment.get("DMS_FRONTEND_DIR", "").length == 0)
    env["frontendDir"] = "";
  try {
    if (env.length > 0)
      config.apply(env, "environment");
  } catch (Exception e)
    logWarn("documents: invalid environment configuration: %s", e.msg);

  auto vcap = environment.get("VCAP_SERVICES", "");
  if (vcap.length > 0) {
    try
      applyVcapServices(config, parseJsonString(vcap));
    catch (Exception e)
      logWarn("documents: cannot parse VCAP_SERVICES: %s", e.msg);
  }
  return config;
}

/// Apply bound services: "documents-config" (user-provided) and "xsuaa".
void applyVcapServices(ref DocumentsConfig config, Json vcap) @trusted {
  auto settings = findServiceCredentials(vcap, "documents-config");
  if (settings.type == Json.Type.object)
    config.apply(settings, "VCAP_SERVICES:documents-config");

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
  auto explicit = environment.get("DMS_CONFIG_FILE", "");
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
  DocumentsConfig cfg;
  cfg.apply(parseJsonString(`{"port": 9000, "storage": "memory", "corsOrigins": "http://a, http://b",
    "accessLog": "true", "maxUploadBytes": "2048"}`), "test");
  assert(cfg.port == 9000 && !cfg.usesFileStorage && cfg.accessLog && cfg.maxUploadBytes == 2048);
  assert(cfg.corsOrigins == ["http://a", "http://b"]);
  assert(cfg.problems.length == 0);
  assert(cfg.contentDirectory == buildPath("data", "content"));

  auto vcap = parseJsonString(`{
    "user-provided": [{"name": "documents-config", "credentials": {"port": "9100", "authMode": "jwt"}}],
    "xsuaa": [{"name": "documents-xsuaa", "tags": ["xsuaa"], "credentials": {
      "verificationkey": "-----BEGIN PUBLIC KEY-----x", "xsappname": "neko-documents!t1", "clientid": "sb-neko-documents!t1"}}]
  }`);
  applyVcapServices(cfg, vcap);
  assert(cfg.port == 9100);
  assert(cfg.xsuaa.enabled && cfg.xsuaa.xsappname == "neko-documents!t1" && cfg.xsuaa.clientId == "sb-neko-documents!t1");

  cfg.jwtSecret = "short";
  assert(cfg.problems.length == 1);
}
