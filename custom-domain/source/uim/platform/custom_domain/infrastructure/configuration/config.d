/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Typed configuration of the modes:
///   server   web console, REST and OData with login, roles and tenants
///   service  the same without the web console
///   desktop  one window for the current user of the system: loopback only,
///            no login, no API, the data in the user's data directory
///
/// Precedence (lowest → highest):
///   built-in defaults → config/default.json → config/<UIM_PROFILE>.json
///   → CUSTOM_DOMAIN_<KEY> environment variables (e.g. CUSTOM_DOMAIN_PORT,
///     CUSTOM_DOMAIN_DATA_FILE) → Cloud Foundry (PORT, VCAP_SERVICES)
///   → explicit overrides (command line, tests)
/// Secrets are accepted from the environment and from bound services only.
module uim.platform.custom_domain.infrastructure.configuration.config;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

enum string configEnvPrefix = "CUSTOM_DOMAIN";

enum string serverMode = "server";
enum string serviceMode = "service";
enum string desktopMode = "desktop";

/// The modes of this program; the first one is the default.
version (CustomDomainServer)
  enum string[] programModes = [serverMode, serviceMode];
else version (CustomDomainHeadless)
  enum string[] programModes = [serviceMode];
else version (CustomDomainDesktop)
  enum string[] programModes = [desktopMode];
else // library and tests
  enum string[] programModes = [serverMode, serviceMode, desktopMode];

/// Keys that must not stand in a configuration file (URLs may contain a password).
private enum string[] secretKeys = ["jwtSecret", "keySecret", "adminPassword", "postgresUrl", "mongoUri"];

struct CustomDomainConfig {
  string mode = programModes[0];
  string serviceName = "uim-custom-domain";
  string serviceVersion = "2.0.0";
  string host = "127.0.0.1";
  ushort port = 8101;
  string storage = "memory"; /// see storageKinds; config/default.json of the programs says file
  string dataFile = "data/custom-domain.json";
  string sqliteFile = "data/custom-domain.db";
  string postgresUrl; /// "" = the bound PostgreSQL service (VCAP_SERVICES)
  string mongoUri; /// "" = the bound MongoDB service (VCAP_SERVICES)
  string mongoDatabase = "custom_domain";
  string desktopStorage = "sqlite"; /// sqlite | file | memory
  string desktopDataDir; /// "" = $XDG_DATA_HOME/uim-custom-domain
  string defaultTenant = "default";
  string restPath = "/api/v1/custom-domain";
  string odataPath = "/odata/v4/custom-domain";
  size_t maxPageSize = 200;
  size_t maxRequestBytes = 4 * 1024 * 1024; /// largest request body
  size_t maxUploadBytes = 64 * 1024 * 1024; /// largest backup or import
  string defaultLanguage = "en"; /// language of messages without Accept-Language (supportedLanguages)
  string authMode = "jwt"; /// open | jwt (built-in login); an XSUAA binding always wins
  string jwtSecret; /// HS256 secret of the built-in login (>= 32 characters; "" = random per start)
  string keySecret; /// encrypts the private keys that the service generates (>= 32 characters; "" = it generates none)
  string dnsServer; /// IP address[:port] of the DNS server for validations; "" = the one of the system
  long tokenTtlSeconds = 3600;
  string adminUser = "admin"; /// created on the first start in jwt mode
  string adminPassword; /// "" = generated and logged once
  uint passwordIterations = 120_000; /// PBKDF2 rounds
  CustomDomainPolicy policy;
  bool httpEnabled = true; /// not set: on without HTTPS
  bool httpsEnabled; /// not set: on with tlsCertFile and tlsKeyFile
  ushort httpsPort = 8443; /// only if both are on; one alone uses port
  string tlsCertFile; /// PEM certificate chain, for HTTPS
  string tlsKeyFile;
  long shutdownDelaySeconds; /// answer on, but report not ready, so that a load balancer looks elsewhere first
  long shutdownGraceSeconds = 8; /// then finish running requests for so long

  Json raw; /// the merged document (incl. "services" from VCAP_SERVICES)
  string[] sources; /// where values came from (for diagnostics)

  bool isDesktop() const {
    return mode == desktopMode;
  }

  /// No web console?
  bool isHeadless() const {
    return mode == serviceMode;
  }

  StorageSettings storageSettings() const {
    return StorageSettings(storage, dataFile, sqliteFile, postgresUrl, mongoUri, mongoDatabase);
  }

  /// The scheme of port.
  string scheme() const {
    return httpEnabled ? "http" : "https";
  }

  /// Effective configuration with secrets masked.
  Json toMaskedJson() @trusted {
    auto j = raw.clone;
    foreach (secret; secretKeys)
      if (secret in j && j[secret].type == Json.Type.string && j[secret].get!string.length)
        j[secret] = "***";
    if ("services" in j)
      j["services"] = "*** (" ~ j["services"].length.to!string ~ " bound services)";
    return j;
  }
}

/// Built-in defaults as JSON (also the set of keys env vars may override).
Json defaultConfigJson() {
  CustomDomainConfig d;
  auto j = Json.emptyObject;
  j["mode"] = d.mode;
  j["serviceName"] = d.serviceName;
  j["serviceVersion"] = d.serviceVersion;
  j["host"] = d.host;
  j["port"] = d.port;
  j["storage"] = d.storage;
  j["dataFile"] = d.dataFile;
  j["sqliteFile"] = d.sqliteFile;
  j["postgresUrl"] = "";
  j["mongoUri"] = "";
  j["mongoDatabase"] = d.mongoDatabase;
  j["desktopStorage"] = d.desktopStorage;
  j["desktopDataDir"] = "";
  j["defaultTenant"] = d.defaultTenant;
  j["restPath"] = d.restPath;
  j["odataPath"] = d.odataPath;
  j["maxPageSize"] = d.maxPageSize;
  j["maxRequestBytes"] = d.maxRequestBytes;
  j["maxUploadBytes"] = d.maxUploadBytes;
  j["defaultLanguage"] = d.defaultLanguage;
  j["authMode"] = d.authMode;
  j["requireAuthentication"] = false;
  j["jwtSecret"] = "";
  j["keySecret"] = "";
  j["dnsServer"] = d.dnsServer;
  j["tokenTtlSeconds"] = d.tokenTtlSeconds;
  j["adminUser"] = d.adminUser;
  j["adminPassword"] = "";
  j["passwordIterations"] = d.passwordIterations;
  j["maxFailedLogins"] = d.policy.maxFailedLogins;
  j["lockSeconds"] = d.policy.lockSeconds;
  j["minPasswordLength"] = d.policy.minPasswordLength;
  j["logRetentionDays"] = d.policy.logRetentionDays;
  j["expiryWarningDays"] = d.policy.expiryWarningDays;
  j["httpEnabled"] = ""; // follows from the others
  j["httpsEnabled"] = "";
  j["httpsPort"] = d.httpsPort;
  j["tlsCertFile"] = d.tlsCertFile;
  j["tlsKeyFile"] = d.tlsKeyFile;
  j["shutdownDelaySeconds"] = d.shutdownDelaySeconds;
  j["shutdownGraceSeconds"] = d.shutdownGraceSeconds;
  return j;
}

/// A setting that stops the start; the message names the environment variable.
private void check(bool valid, string key, lazy string message) {
  if (!valid)
    throw new Exception(configEnvPrefix ~ "_" ~ toEnvName(key) ~ ": " ~ message);
}

private void refuseSecretsInFiles(string configDir) @trusted {
  import std.file : exists, readText;
  import std.path : buildPath;
  import std.process : environment;

  auto profile = environment.get("UIM_PROFILE", "");
  foreach (name; ["default"] ~ (profile.length ? [profile] : null)) {
    auto file = buildPath(configDir, name ~ ".json");
    if (!exists(file))
      continue;
    auto j = parseJsonString(readText(file));
    if (j.isObject)
      foreach (key; secretKeys)
        check(text(j, key, "").length == 0, key, "set this secret in the environment, not in " ~ file);
  }
}

/// The URL of a bound service: its "uri", or for PostgreSQL its parts.
private string boundUrl(Json config, string scheme, const string[] labels) @trusted {
  import std.uri : encodeComponent;

  foreach (label; labels) {
    auto c = serviceCredentials(config, label);
    if (!c.isObject)
      continue;
    foreach (key; ["uri", "url"])
      if (text(c, key, "").canFind("://"))
        return text(c, key, "");
    string first(string[] keys...) {
      foreach (k; keys)
        if (k in c && c[k].type != Json.Type.null_)
          return c[k].type == Json.Type.string ? c[k].get!string : c[k].toString;
      return "";
    }

    return scheme ~ "://" ~ encodeComponent(first("username", "user")) ~ ":" ~ encodeComponent(first("password")) ~ "@" ~ first(
      "hostname", "host") ~ ":" ~ first("port") ~ "/" ~ first("dbname", "database", "name");
  }
  return "";
}

/// The data directory of the current user.
private string userDataDir() @trusted {
  import std.path : buildPath, expandTilde, isAbsolute;
  import std.process : environment;

  auto base = environment.get("XDG_DATA_HOME", "");
  return buildPath(base.length && isAbsolute(base) ? base : expandTilde("~/.local/share"), "uim-custom-domain");
}

/// Configuration files of the desktop.
string userConfigDir() @trusted {
  import std.path : buildPath, expandTilde, isAbsolute;
  import std.process : environment;

  auto base = environment.get("XDG_CONFIG_HOME", "");
  return buildPath(base.length && isAbsolute(base) ? base : expandTilde("~/.config"), "uim-custom-domain");
}

/// The language of the desktop session ("de_DE.UTF-8" → "de"), else English.
string systemLanguage() @trusted {
  import std.process : environment;

  foreach (name; ["LC_ALL", "LC_MESSAGES", "LANG"]) {
    auto value = environment.get(name, "");
    if (value.length == 0)
      continue;
    auto end = value.countUntil!(c => c == '.' || c == '@');
    auto code = languageOf(end < 0 ? value : value[0 .. end]);
    return code.length ? code : fallbackLanguage;
  }
  return fallbackLanguage;
}

/// Load the layered configuration.
CustomDomainConfig loadCustomDomainConfig(Json[string] overrides = null, string configDir = "config") @trusted {
  import std.file : exists;
  import std.path : buildPath;

  refuseSecretsInFiles(configDir);
  auto j = loadServiceConfiguration(configEnvPrefix, defaultConfigJson(), configDir);
  foreach (k, v; overrides)
    j[k] = v;

  CustomDomainConfig c;
  c.raw = j;
  c.sources = ["defaults"];
  if (exists(buildPath(configDir, "default.json")))
    c.sources ~= buildPath(configDir, "default.json");
  c.sources ~= configEnvPrefix ~ "_* env";
  if (overrides.length)
    c.sources ~= "command line";

  c.mode = text(j, "mode", c.mode).strip.toLower;
  c.serviceName = text(j, "serviceName", c.serviceName);
  c.serviceVersion = text(j, "serviceVersion", c.serviceVersion);
  c.host = text(j, "host", c.host);
  if ("application" in j && c.host == "127.0.0.1")
    c.host = "0.0.0.0"; // Cloud Foundry routes to the container from outside
  auto port = number(j, "port", c.port);
  check(port >= 0 && port <= ushort.max, "port", "must be between 1 and 65535, or 0 for a free one");
  c.port = cast(ushort) port;
  c.storage = text(j, "storage", c.storage);
  c.storage = c.storage.strip.toLower;
  c.dataFile = text(j, "dataFile", c.dataFile);
  c.sqliteFile = text(j, "sqliteFile", c.sqliteFile);
  c.postgresUrl = text(j, "postgresUrl", "");
  if (c.postgresUrl.length == 0)
    c.postgresUrl = boundUrl(j, "postgresql", ["postgresql-db", "postgresql", "postgres"]);
  c.mongoUri = text(j, "mongoUri", "");
  if (c.mongoUri.length == 0)
    c.mongoUri = boundUrl(j, "mongodb", ["mongodb"]);
  c.mongoDatabase = text(j, "mongoDatabase", c.mongoDatabase);
  c.desktopStorage = text(j, "desktopStorage", c.desktopStorage).strip.toLower;
  c.desktopDataDir = text(j, "desktopDataDir", "");
  c.defaultTenant = text(j, "defaultTenant", c.defaultTenant);
  c.restPath = "/" ~ text(j, "restPath", c.restPath).strip("/");
  c.odataPath = "/" ~ text(j, "odataPath", c.odataPath).strip("/");
  c.maxPageSize = cast(size_t) number(j, "maxPageSize", c.maxPageSize);
  c.maxRequestBytes = cast(size_t) number(j, "maxRequestBytes", c.maxRequestBytes);
  c.maxUploadBytes = cast(size_t) number(j, "maxUploadBytes", c.maxUploadBytes);
  c.defaultLanguage = text(j, "defaultLanguage", c.defaultLanguage).strip.toLower;
  c.authMode = text(j, "authMode", c.authMode).strip.toLower;
  if (flag(j, "requireAuthentication", false)) // compatibility: requireAuthentication = built-in login
    c.authMode = "jwt";
  c.jwtSecret = text(j, "jwtSecret", "");
  c.keySecret = text(j, "keySecret", "");
  c.dnsServer = text(j, "dnsServer", "").strip;
  c.tokenTtlSeconds = number(j, "tokenTtlSeconds", c.tokenTtlSeconds);
  c.adminUser = text(j, "adminUser", c.adminUser);
  c.adminPassword = text(j, "adminPassword", "");
  c.passwordIterations = cast(uint) number(j, "passwordIterations", c.passwordIterations);
  c.policy.maxFailedLogins = cast(int) number(j, "maxFailedLogins", c.policy.maxFailedLogins);
  c.policy.lockSeconds = number(j, "lockSeconds", c.policy.lockSeconds);
  c.policy.minPasswordLength = cast(size_t) number(j, "minPasswordLength", c.policy.minPasswordLength);
  c.policy.logRetentionDays = number(j, "logRetentionDays", c.policy.logRetentionDays);
  c.policy.expiryWarningDays = number(j, "expiryWarningDays", c.policy.expiryWarningDays);
  c.policy.providerTenant = c.defaultTenant;
  c.policy.defaultLanguage = c.defaultLanguage;
  c.tlsCertFile = text(j, "tlsCertFile", c.tlsCertFile);
  c.tlsKeyFile = text(j, "tlsKeyFile", c.tlsKeyFile);
  c.httpsEnabled = switched(j, "httpsEnabled", c.tlsCertFile.length > 0);
  c.httpEnabled = switched(j, "httpEnabled", !c.httpsEnabled);
  auto httpsPort = number(j, "httpsPort", c.httpsPort);
  check(httpsPort >= 0 && httpsPort <= ushort.max, "httpsPort", "must be between 1 and 65535, or 0 for a free one");
  c.httpsPort = cast(ushort) httpsPort;
  c.shutdownDelaySeconds = number(j, "shutdownDelaySeconds", c.shutdownDelaySeconds);
  c.shutdownGraceSeconds = number(j, "shutdownGraceSeconds", c.shutdownGraceSeconds);
  validateConfig(c);
  if (c.isDesktop) {
    import std.path : buildPath;

    auto dir = c.desktopDataDir.length ? c.desktopDataDir : userDataDir;
    c.storage = c.desktopStorage;
    c.sqliteFile = buildPath(dir, "custom-domain.db");
    c.dataFile = buildPath(dir, "custom-domain.json");
    c.authMode = desktopMode;
    c.policy.singleUser = true;
    c.host = "127.0.0.1";
    c.port = 0; // a free one
    c.tlsCertFile = c.tlsKeyFile = "";
    c.httpEnabled = true;
    c.httpsEnabled = false;
  }
  return c;
}

void validateConfig(const CustomDomainConfig c) {
  void oneOf(string key, string value, const string[] allowed) {
    check(allowed.canFind(value), key, "must be one of " ~ allowed.join(", ") ~ ", not '" ~ value ~ "'");
  }

  void between(string key, long value, long least, long most) {
    check(value >= least && value <= most, key, "must be between " ~ least.to!string ~ " and " ~ most.to!string);
  }

  oneOf("mode", c.mode, programModes);
  oneOf("storage", c.storage, storageKinds);
  oneOf("desktopStorage", c.desktopStorage, ["sqlite", "file", "memory"]);
  oneOf("defaultLanguage", c.defaultLanguage, supportedLanguages);
  oneOf("authMode", c.authMode, ["open", "jwt"]);
  if (!c.isDesktop) {
    check(c.storage != "postgres" || c.postgresUrl.length, "postgresUrl", "needed for storage 'postgres' (or bind a PostgreSQL service)");
    check(c.storage != "mongodb" || c.mongoUri.length, "mongoUri", "needed for storage 'mongodb' (or bind a MongoDB service)");
  }
  check(isValidId(c.defaultTenant), "defaultTenant", "'" ~ c.defaultTenant ~ "' is not a valid tenant id");
  check(c.restPath != c.odataPath, "odataPath", "must differ from restPath");
  check((c.tlsCertFile.length > 0) == (c.tlsKeyFile.length > 0), "tlsKeyFile", "tlsCertFile and tlsKeyFile belong together");
  if (!c.isDesktop) {
    check(c.httpEnabled || c.httpsEnabled, "httpEnabled", "HTTP and HTTPS cannot both be disabled");
    check(!c.httpsEnabled || c.tlsCertFile.length, "tlsCertFile", "needed for HTTPS, together with tlsKeyFile");
    check(!c.httpEnabled || !c.httpsEnabled || c.port == 0 || c.port != c.httpsPort, "httpsPort", "must differ from port");
  }
  check(c.jwtSecret.length == 0 || c.jwtSecret.length >= 32, "jwtSecret", "must have at least 32 characters");
  check(c.keySecret.length == 0 || c.keySecret.length >= 32, "keySecret", "must have at least 32 characters");
  check(c.keySecret.length == 0 || c.keySecret != c.jwtSecret, "keySecret", "must differ from CUSTOM_DOMAIN_JWT_SECRET");
  check(c.dnsServer.length == 0 || isServerAddress(c.dnsServer), "dnsServer", "must be an IP address, for example 192.0.2.53, 192.0.2.53:5353 or [2001:db8::53]:53");
  between("maxRequestBytes", c.maxRequestBytes, 4096, 1L << 30);
  between("maxUploadBytes", c.maxUploadBytes, c.maxRequestBytes, 1L << 30);
  between("tokenTtlSeconds", c.tokenTtlSeconds, 60, 7 * 86_400);
  between("passwordIterations", c.passwordIterations, 1000, 10_000_000);
  check(isValidId(c.adminUser), "adminUser", "'" ~ c.adminUser ~ "' is not a valid user name");
  between("minPasswordLength", c.policy.minPasswordLength, 8, 128);
  between("expiryWarningDays", c.policy.expiryWarningDays, 1, 365);
  between("shutdownDelaySeconds", c.shutdownDelaySeconds, 0, 300);
  between("shutdownGraceSeconds", c.shutdownGraceSeconds, 0, 300);
  between("logRetentionDays", c.policy.logRetentionDays, 1, 3650);
}

private string text(Json j, string key, string fallback) {
  return key in j && j[key].type == Json.Type.string ? j[key].get!string : fallback;
}

private long number(Json j, string key, long fallback) {
  if (key !in j)
    return fallback;
  if (j[key].type == Json.Type.int_)
    return j[key].get!long;
  if (j[key].type == Json.Type.float_)
    return cast(long) j[key].get!double;
  check(j[key].type != Json.Type.string, key, "'" ~ text(j, key, "") ~ "' is not a number");
  return fallback;
}

/// A switch that may be left open ("" = fallback).
private bool switched(Json j, string key, bool fallback) {
  if (key in j && j[key].type == Json.Type.bool_)
    return j[key].get!bool;
  auto value = text(j, key, "").strip.toLower;
  if (value.length == 0)
    return fallback;
  auto on = ["true", "1", "yes", "on"].canFind(value);
  check(on || ["false", "0", "no", "off"].canFind(value), key, "must be true or false, not '" ~ value ~ "'");
  return on;
}

private bool flag(Json j, string key, bool fallback) {
  return key in j && j[key].type == Json.Type.bool_ ? j[key].get!bool : fallback;
}

///
unittest {
  Json[string] o;
  o["storage"] = "memory";
  o["port"] = 9001;
  o["odataPath"] = "odata/v4/cd/";
  auto c = loadCustomDomainConfig(o, "/nonexistent");
  assert(c.port == 9001 && c.storage == "memory" && c.odataPath == "/odata/v4/cd");
  assert(c.toMaskedJson()["port"].get!long == 9001);
  assert(c.httpEnabled && !c.httpsEnabled && c.policy.expiryWarningDays == 30);
  assert(c.host == "127.0.0.1" && c.authMode == "jwt" && c.policy.providerTenant == "default");
  o["authMode"] = "open";
  o["requireAuthentication"] = true;
  o["adminPassword"] = "correct horse";
  c = loadCustomDomainConfig(o, "/nonexistent");
  assert(c.authMode == "jwt" && c.toMaskedJson()["adminPassword"].get!string == "***");
}

/// Errors name the variable; bound services; the desktop.
unittest {
  string error(string key, Json value) {
    try
      loadCustomDomainConfig([key: value], "/nonexistent");
    catch (Exception e)
      return e.msg;
    return "";
  }

  assert(error("port", Json("abc")).startsWith("CUSTOM_DOMAIN_PORT: ") && error("port", Json(70_000)).length);
  assert(error("storage", Json("tape")).startsWith("CUSTOM_DOMAIN_STORAGE: "));
  assert(error("storage", Json("postgres")).startsWith("CUSTOM_DOMAIN_POSTGRES_URL: "));
  assert(error("jwtSecret", Json("short")).startsWith("CUSTOM_DOMAIN_JWT_SECRET: "));

  auto services = parseJsonString(`{"db": {"label": "postgresql-db", "tags": [], "credentials":
    {"username": "u", "password": "p@/", "hostname": "h", "port": "5432", "dbname": "d"}}}`);
  auto c = loadCustomDomainConfig(["storage": Json("postgres"), "services": services, "application": Json.emptyObject], "/nonexistent");
  assert(c.postgresUrl == "postgresql://u:p%40%2F@h:5432/d" && c.host == "0.0.0.0");

  c = loadCustomDomainConfig(["mode": Json("desktop"), "host": Json("0.0.0.0"), "desktopDataDir": Json("/x")], "/nonexistent");
  assert(c.isDesktop && c.host == "127.0.0.1" && c.port == 0 && c.storage == "sqlite" && c.sqliteFile == "/x/custom-domain.db");
}

/// HTTP and HTTPS: what follows if nothing is said, and each switch.
unittest {
  import std.exception : collectExceptionMsg;

  CustomDomainConfig load(string http, string https, bool files, int port = 8101) {
    Json[string] o = ["httpEnabled": Json(http), "httpsEnabled": Json(https), "port": Json(port)];
    if (files) {
      o["tlsCertFile"] = "c.pem";
      o["tlsKeyFile"] = "k.pem";
    }
    return loadCustomDomainConfig(o, "/nonexistent");
  }

  bool[2] on(string http, string https, bool files) {
    auto c = load(http, https, files);
    return [c.httpEnabled, c.httpsEnabled];
  }

  assert(on("", "", false) == [true, false] && on("", "", true) == [false, true]);
  assert(on("true", "", true) == [true, true] && on("", "off", true) == [true, false] && on("false", "true", true) == [false, true]);
  assert(load("", "", true).scheme == "https" && load("on", "on", true).scheme == "http");
  assert(collectExceptionMsg(load("false", "", false)).startsWith("CUSTOM_DOMAIN_HTTP_ENABLED: "));
  assert(collectExceptionMsg(load("false", "false", true)).startsWith("CUSTOM_DOMAIN_HTTP_ENABLED: "));
  assert(collectExceptionMsg(load("", "true", false)).startsWith("CUSTOM_DOMAIN_TLS_CERT_FILE: "));
  assert(collectExceptionMsg(load("maybe", "", false)).startsWith("CUSTOM_DOMAIN_HTTP_ENABLED: "));
  assert(collectExceptionMsg(load("true", "true", true, 8443)).startsWith("CUSTOM_DOMAIN_HTTPS_PORT: "));
}

/// Secrets in a file are refused.
unittest {
  import std.exception : collectExceptionMsg;
  import std.file : mkdirRecurse, rmdirRecurse, tempDir, write;
  import std.path : buildPath;
  import std.uuid : randomUUID;

  auto dir = buildPath(tempDir, "uim-cd-" ~ randomUUID.toString);
  mkdirRecurse(dir);
  scope (exit)
    rmdirRecurse(dir);
  write(buildPath(dir, "default.json"), `{"adminPassword": "correct horse"}`);
  assert(collectExceptionMsg(loadCustomDomainConfig(null, dir)).startsWith("CUSTOM_DOMAIN_ADMIN_PASSWORD: "));
}
