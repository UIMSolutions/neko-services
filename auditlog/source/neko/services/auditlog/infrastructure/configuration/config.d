/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.infrastructure.configuration.config;

import std.file : exists, readText, thisExePath;
import std.path : buildPath, dirName;
import std.process : environment;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.infrastructure;

@safe:

enum string auditLogVersion = "2.0.0";

/// How requests are authenticated.
enum AuthMode : string {
  session = "session", /// user name and password or a verified JWT
  headers = "headers", /// X-Tenant-Id and X-User-Id are believed; only behind a trusted proxy
  local = "local", /// one desktop user, full rights, guarded by a start-up token
}

/// Service configuration.
///
/// Defaults here < config file (AL_CONFIG_FILE or config/default.json) < AL_* environment
/// variables < bound Cloud Foundry services. Secrets never come from the config file.
struct AuditLogConfig {
  string serviceName = "AuditLog Service";
  string host = "127.0.0.1";
  ushort port = 8085;
  string logLevel = "info";
  string storage = "memory"; /// memory, file, sqlite, postgres, mongodb
  string dataDir = "data";
  string mongoDatabase = "auditlog";
  string defaultTenant = "default"; /// also the platform tenant, which manages the others
  string defaultLanguage = "en";
  string odataPath = "/odata/v4/auditlog";
  string publicDir = ""; /// "" = search next to the program
  string authMode = AuthMode.session;
  string jwtIssuer;
  string jwtAudience;
  int sessionHours = 12;
  bool secureCookies; /// set behind an HTTPS proxy; implied by tlsCert
  string tlsCert;
  string tlsKey;
  int maxUploadMb = 64;
  int shutdownDelaySeconds = 0; /// stay reachable this long after SIGTERM, reporting "not ready"
  int retentionIntervalMinutes = 0; /// 0 = off
  string[] retentionTenants; /// empty = all active tenants

  // Secrets, from the environment or bound services only
  string databaseUrl;
  string adminUser = "admin";
  string adminPassword;
  string jwtPublicKey;

  string[] sources = ["defaults"]; /// where the values came from

  /// Applies an object of settings. `trusted` sources may also set secrets.
  void apply(Json values, string source, bool trusted = false) {
    if (values.type != Json.Type.object)
      throw new AuditValidationException(source ~ ": expected an object");
    static immutable secrets = ["databaseUrl", "adminUser", "adminPassword", "jwtPublicKey"];
    static foreach (i, name; FieldNameTuple!AuditLogConfig) {{
      static if (name != "sources")
        if (auto v = name in values) {
          if (!trusted && secrets.canFind(name) && name != "adminUser")
            throw new AuditValidationException(source ~ ": " ~ name ~ " is a secret, set it in the environment");
          try
            this.tupleof[i] = convert!(typeof(this.tupleof[i]))(*v);
          catch (Exception)
            throw new AuditValidationException(source ~ ": " ~ name ~ " has an invalid value");
        }
    }}
    sources ~= source;
  }

  /// Stops a start with settings that cannot work, naming the variable to fix.
  void validate() const {
    void demand(bool ok, lazy string message) {
      if (!ok)
        throw new AuditValidationException(message);
    }

    demand(["memory", "file", "sqlite", "postgres", "mongodb"].canFind(storage),
      "AL_STORAGE must be memory, file, sqlite, postgres or mongodb, not '" ~ storage ~ "'");
    demand(!["postgres", "mongodb"].canFind(storage) || databaseUrl.length > 0,
      "AL_DATABASE_URL is required for AL_STORAGE=" ~ storage);
    demand([EnumMembers!AuthMode].any!(m => m == authMode), "AL_AUTH_MODE must be session, headers or local");
    demand(isValidTenantKey(defaultTenant), "AL_DEFAULT_TENANT may use letters, digits, - and _");
    demand(["en", "de", "fr", "ja"].canFind(defaultLanguage), "AL_DEFAULT_LANGUAGE must be en, de, fr or ja");
    demand((tlsCert.length > 0) == (tlsKey.length > 0), "AL_TLS_CERT and AL_TLS_KEY belong together");
    demand(sessionHours > 0, "AL_SESSION_HOURS must be positive");
    demand(maxUploadMb > 0, "AL_MAX_UPLOAD_MB must be positive");
    demand(shutdownDelaySeconds >= 0, "AL_SHUTDOWN_DELAY must not be negative");
    demand(odataPath.startsWith("/"), "AL_ODATA_PATH must start with /");
    demand(retentionTenants.all!(t => isValidTenantKey(t)), "AL_RETENTION_TENANTS has an invalid tenant id");
  }

  private static T convert(T)(Json v) {
    static if (is(T == string[])) {
      if (v.type == Json.Type.array)
        return v.get!(Json[]).map!(i => i.get!string).array;
      return v.get!string.split(",").map!(s => s.strip).filter!(s => s.length > 0).array;
    } else static if (is(T == string))
      return v.get!string;
    else static if (is(T == bool)) {
      if (v.type == Json.Type.bool_)
        return v.get!bool;
      if (v.get!string == "true" || v.get!string == "1")
        return true;
      if (v.get!string == "false" || v.get!string == "0")
        return false;
      throw new AuditValidationException("not a flag");
    } else
      return v.type == Json.Type.string ? v.get!string.to!T : v.get!long.to!T;
  }
}

/// Environment variable of each setting.
private immutable string[2][] environmentNames = [
  ["AL_SERVICE_NAME", "serviceName"], ["AL_HOST", "host"], ["PORT", "port"], ["AL_PORT", "port"],
  ["AL_LOG_LEVEL", "logLevel"], ["AL_STORAGE", "storage"], ["AL_DATA_DIR", "dataDir"],
  ["AL_MONGO_DATABASE", "mongoDatabase"], ["AL_DEFAULT_TENANT", "defaultTenant"],
  ["AL_DEFAULT_LANGUAGE", "defaultLanguage"], ["AL_ODATA_PATH", "odataPath"], ["AL_PUBLIC_DIR", "publicDir"],
  ["AL_AUTH_MODE", "authMode"], ["AL_JWT_ISSUER", "jwtIssuer"], ["AL_JWT_AUDIENCE", "jwtAudience"],
  ["AL_SESSION_HOURS", "sessionHours"], ["AL_SECURE_COOKIES", "secureCookies"], ["AL_TLS_CERT", "tlsCert"],
  ["AL_TLS_KEY", "tlsKey"], ["AL_MAX_UPLOAD_MB", "maxUploadMb"], ["AL_SHUTDOWN_DELAY", "shutdownDelaySeconds"],
  ["AL_RETENTION_INTERVAL", "retentionIntervalMinutes"], ["AL_RETENTION_TENANTS", "retentionTenants"],
  ["AL_DATABASE_URL", "databaseUrl"], ["AL_ADMIN_USER", "adminUser"], ["AL_ADMIN_PASSWORD", "adminPassword"],
  ["AL_JWT_PUBLIC_KEY", "jwtPublicKey"],
];

/// Loads and validates the configuration.
AuditLogConfig loadConfig() {
  return loadConfig(environment.toAA);
}

/// ditto
AuditLogConfig loadConfig(string[string] env) {
  AuditLogConfig config;

  auto file = locateConfigFile(env.get("AL_CONFIG_FILE", ""));
  if (file.length)
    config.apply(parseJsonString((() @trusted => readText(file))()), file);

  if ("VCAP_APPLICATION" in env) { // Cloud Foundry routes traffic from outside the container
    config.host = "0.0.0.0";
    config.secureCookies = true;
  }
  foreach (pair; environmentNames)
    if (env.get(pair[0], "").length) {
      auto one = Json.emptyObject;
      one[pair[1]] = env[pair[0]];
      config.apply(one, pair[0], true);
    }
  if (env.get("VCAP_SERVICES", "").length)
    applyBoundServices(config, parseJsonString(env["VCAP_SERVICES"]));

  config.validate();
  return config;
}

/// Reads bindings: a user-provided "auditlog-config", XSUAA, and PostgreSQL or MongoDB.
void applyBoundServices(ref AuditLogConfig config, Json services) {
  auto own = findServiceCredentials(services, "auditlog-config");
  if (own.type == Json.Type.object)
    config.apply(own, "VCAP_SERVICES auditlog-config", true);

  auto xsuaa = findServiceCredentials(services, "xsuaa");
  if (xsuaa.type == Json.Type.object && config.jwtPublicKey.length == 0) {
    config.jwtPublicKey = fieldString(xsuaa, "verificationkey");
    config.jwtAudience = fieldString(xsuaa, "xsappname");
    config.sources ~= "VCAP_SERVICES xsuaa";
  }
  foreach (pair; [["postgres", "postgresql"], ["mongodb", "mongodb"]]) {
    auto db = findServiceCredentials(services, pair[1]);
    if (config.storage == pair[0] && db.type == Json.Type.object && config.databaseUrl.length == 0) {
      config.databaseUrl = fieldString(db, "uri");
      config.sources ~= "VCAP_SERVICES " ~ pair[1];
    }
  }
}

/// Credentials of a bound service by label, instance name, binding name or tag.
Json findServiceCredentials(Json services, string wanted) {
  if (services.type == Json.Type.object)
    foreach (string label, Json instances; services.byKeyValue)
      if (instances.type == Json.Type.array)
        foreach (Json i; instances.byValue)
          if ((label == wanted || label.startsWith(wanted ~ "-") || fieldString(i, "name") == wanted
              || fieldString(i, "binding_name") == wanted || fieldStrings(i, "tags").canFind(wanted))
              && "credentials" in i)
            return i["credentials"];
  return Json.undefined;
}

/// Directory with the static files: next to the program when installed, in the project during development.
string locatePublicDir(const AuditLogConfig config) {
  if (config.publicDir.length)
    return config.publicDir;
  auto exe = (() @trusted => thisExePath.dirName)();
  foreach (c; [buildPath(exe, "public"), buildPath(exe, "..", "public"),
      buildPath(exe, "..", "share", "neko-auditlog", "public"), "public"])
    if (buildPath(c, "app.js").exists)
      return c;
  throw new AuditValidationException("The static files were not found, set AL_PUBLIC_DIR");
}

private string locateConfigFile(string explicit) {
  if (explicit.length) {
    if (!explicit.exists)
      throw new AuditValidationException("AL_CONFIG_FILE does not exist: " ~ explicit);
    return explicit;
  }
  auto exe = (() @trusted => thisExePath.dirName)();
  foreach (c; [buildPath("config", "default.json"), buildPath(exe, "config", "default.json"),
      buildPath(exe, "..", "config", "default.json")])
    if (c.exists)
      return c;
  return "";
}
///
unittest {
  import std.exception : assertThrown;

  auto c = loadConfig(["AL_PORT": "9000", "AL_STORAGE": "file", "AL_RETENTION_TENANTS": "a, b", "AL_SECURE_COOKIES": "true"]);
  assert(c.port == 9000 && c.storage == "file" && c.retentionTenants == ["a", "b"] && c.secureCookies);
  assertThrown!AuditValidationException(loadConfig(["AL_PORT": "many"]));
  assertThrown!AuditValidationException(loadConfig(["AL_STORAGE": "tape"]));
  assertThrown!AuditValidationException(loadConfig(["AL_STORAGE": "postgres"])); // no URL
  AuditLogConfig f;
  assertThrown!AuditValidationException(f.apply(parseJsonString(`{"adminPassword": "x"}`), "file"));

  auto cf = loadConfig(["VCAP_APPLICATION": "{}", "PORT": "8080", "AL_STORAGE": "postgres", "VCAP_SERVICES":
      `{"postgresql-db": [{"name": "db", "credentials": {"uri": "postgres://x"}}],
        "xsuaa": [{"name": "u", "credentials": {"verificationkey": "k", "xsappname": "app"}}]}`]);
  assert(cf.host == "0.0.0.0" && cf.port == 8080 && cf.databaseUrl == "postgres://x");
  assert(cf.jwtPublicKey == "k" && cf.jwtAudience == "app");
}
