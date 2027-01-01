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
///   → TRANSLATION_<KEY> environment variables (e.g. TRANSLATION_PORT,
///     TRANSLATION_DATA_FILE) → Cloud Foundry (PORT, VCAP_SERVICES)
///   → explicit overrides (command line, tests)
/// Secrets are accepted from the environment and from bound services only.
module uim.platform.translation.infrastructure.configuration.config;

import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure;
import uim.platform.translation.ports;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

enum string configEnvPrefix = "TRANSLATION";

enum string serverMode = "server";
enum string serviceMode = "service";
enum string desktopMode = "desktop";

/// The modes of this program; the first one is the default.
version (TranslationServer)
  enum string[] programModes = [serverMode, serviceMode];
else version (TranslationHeadless)
  enum string[] programModes = [serviceMode];
else version (TranslationDesktop)
  enum string[] programModes = [desktopMode];
else // library and tests
  enum string[] programModes = [serverMode, serviceMode, desktopMode];

/// Keys that must not stand in a configuration file (URLs may contain a password).
private enum string[] secretKeys = ["jwtSecret", "adminPassword", "postgresUrl", "mongoUri"];

struct TranslationConfig {
  string mode = programModes[0];
  string serviceName = "uim-translation";
  string serviceVersion = "2.0.0";
  string host = "127.0.0.1";
  ushort port = 8096;
  string storage = "memory"; /// see storageKinds; config/default.json of the programs says file
  string dataFile = "data/translation.json";
  string sqliteFile = "data/translation.db";
  string postgresUrl; /// "" = the bound PostgreSQL service (VCAP_SERVICES)
  string mongoUri; /// "" = the bound MongoDB service (VCAP_SERVICES)
  string mongoDatabase = "translation";
  string desktopStorage = "sqlite"; /// sqlite | file | memory
  string desktopDataDir; /// "" = $XDG_DATA_HOME/uim-translation
  string defaultTenant = "default";
  string restPath = "/api/v1/translation";
  string odataPath = "/odata/v4/translation";
  size_t maxPageSize = 200;
  size_t maxRequestBytes = 4 * 1024 * 1024; /// largest request body
  size_t maxUploadBytes = 64 * 1024 * 1024; /// largest backup or import
  string defaultLanguage = "en"; /// language of messages without Accept-Language (supportedLanguages)
  string authMode = "jwt"; /// open | jwt (built-in login); an XSUAA binding always wins
  string jwtSecret; /// HS256 secret of the built-in login (>= 32 characters; "" = random per start)
  string[] providers = ["mltr", "machineMt", "companyMltr", "llm"]; /// available translation engines
  long jobIntervalSeconds = 5; /// processing of pending jobs (0 = off)
  long tokenTtlSeconds = 3600;
  string adminUser = "admin"; /// created on the first start in jwt mode
  string adminPassword; /// "" = generated and logged once
  uint passwordIterations = 120_000; /// PBKDF2 rounds
  TranslationPolicy policy;
  bool httpEnabled = true;
  bool httpsEnabled; /// needs tlsCertFile and tlsKeyFile
  ushort httpsPort = 8443; /// port is that of HTTP
  string tlsCertFile; /// PEM certificate chain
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

  /// Are HTTP and HTTPS offered side by side?
  bool isDual() const {
    return httpEnabled && httpsEnabled;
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
  TranslationConfig d;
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
  j["tokenTtlSeconds"] = d.tokenTtlSeconds;
  j["adminUser"] = d.adminUser;
  j["adminPassword"] = "";
  j["passwordIterations"] = d.passwordIterations;
  j["maxFailedLogins"] = d.policy.maxFailedLogins;
  j["lockSeconds"] = d.policy.lockSeconds;
  j["minPasswordLength"] = d.policy.minPasswordLength;
  j["logRetentionDays"] = d.policy.logRetentionDays;
  j["providers"] = d.providers.join(",");
  j["defaultProvider"] = cast(string) d.policy.limits.defaultProvider;
  j["jobIntervalSeconds"] = d.jobIntervalSeconds;
  j["maxTextLength"] = d.policy.limits.maxTextLength;
  j["maxBatchSize"] = d.policy.limits.maxBatchSize;
  j["maxDocumentLength"] = d.policy.limits.maxDocumentLength;
  j["httpEnabled"] = ""; // "" = see readProtocols
  j["httpsEnabled"] = "";
  j["httpsPort"] = "";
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
  return buildPath(base.length && isAbsolute(base) ? base : expandTilde("~/.local/share"), "uim-translation");
}

/// Configuration files of the desktop.
string userConfigDir() @trusted {
  import std.path : buildPath, expandTilde, isAbsolute;
  import std.process : environment;

  auto base = environment.get("XDG_CONFIG_HOME", "");
  return buildPath(base.length && isAbsolute(base) ? base : expandTilde("~/.config"), "uim-translation");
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
TranslationConfig loadTranslationConfig(Json[string] overrides = null, string configDir = "config") @trusted {
  import std.file : exists;
  import std.path : buildPath;

  refuseSecretsInFiles(configDir);
  auto j = loadServiceConfiguration(configEnvPrefix, defaultConfigJson(), configDir);
  foreach (k, v; overrides)
    j[k] = v;

  TranslationConfig c;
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
  c.port = portOf(j, "port", c.port);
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
  c.tokenTtlSeconds = number(j, "tokenTtlSeconds", c.tokenTtlSeconds);
  c.adminUser = text(j, "adminUser", c.adminUser);
  c.adminPassword = text(j, "adminPassword", "");
  c.passwordIterations = cast(uint) number(j, "passwordIterations", c.passwordIterations);
  c.policy.maxFailedLogins = cast(int) number(j, "maxFailedLogins", c.policy.maxFailedLogins);
  c.policy.lockSeconds = number(j, "lockSeconds", c.policy.lockSeconds);
  c.policy.minPasswordLength = cast(size_t) number(j, "minPasswordLength", c.policy.minPasswordLength);
  c.policy.logRetentionDays = number(j, "logRetentionDays", c.policy.logRetentionDays);
  c.providers = list(j, "providers", c.providers);
  c.jobIntervalSeconds = number(j, "jobIntervalSeconds", c.jobIntervalSeconds);
  auto provider = text(j, "defaultProvider", "");
  check(c.providers.length > 0, "providers", "names no translation provider");
  foreach (p; c.providers ~ (provider.length ? [provider] : null))
    check(domainEnumValues!TranslationProvider.canFind(p), c.providers.canFind(p) ? "providers" : "defaultProvider",
      "'" ~ p ~ "' is not one of " ~ domainEnumValues!TranslationProvider.join(", "));
  c.policy.limits.defaultProvider = parseDomainEnumOr!TranslationProvider(provider, c.policy.limits.defaultProvider, "defaultProvider");
  auto limits = &c.policy.limits;
  between("maxTextLength", number(j, "maxTextLength", limits.maxTextLength), 1, 1_000_000);
  between("maxBatchSize", number(j, "maxBatchSize", limits.maxBatchSize), 1, 10_000);
  between("maxDocumentLength", number(j, "maxDocumentLength", limits.maxDocumentLength), 1, 100_000_000);
  limits.maxTextLength = cast(size_t) number(j, "maxTextLength", limits.maxTextLength);
  limits.maxBatchSize = cast(size_t) number(j, "maxBatchSize", limits.maxBatchSize);
  limits.maxDocumentLength = cast(size_t) number(j, "maxDocumentLength", limits.maxDocumentLength);
  c.policy.providerTenant = c.defaultTenant;
  c.policy.defaultLanguage = c.defaultLanguage;
  c.tlsCertFile = text(j, "tlsCertFile", c.tlsCertFile);
  c.tlsKeyFile = text(j, "tlsKeyFile", c.tlsKeyFile);
  readProtocols(c, j);
  c.shutdownDelaySeconds = number(j, "shutdownDelaySeconds", c.shutdownDelaySeconds);
  c.shutdownGraceSeconds = number(j, "shutdownGraceSeconds", c.shutdownGraceSeconds);
  validateConfig(c);
  if (c.isDesktop) {
    import std.path : buildPath;

    auto dir = c.desktopDataDir.length ? c.desktopDataDir : userDataDir;
    c.storage = c.desktopStorage;
    c.sqliteFile = buildPath(dir, "translation.db");
    c.dataFile = buildPath(dir, "translation.json");
    c.authMode = desktopMode;
    c.policy.singleUser = true;
    c.host = "127.0.0.1";
    c.port = 0; // a free one
    c.httpEnabled = true;
    c.httpsEnabled = false;
    c.tlsCertFile = c.tlsKeyFile = "";
  }
  return c;
}

/// Which of HTTP and HTTPS are offered. What is not set: HTTPS with a certificate, HTTP without HTTPS. HTTPS alone
/// uses "port" unless "httpsPort" is set; next to HTTP it uses 8443.
private void readProtocols(ref TranslationConfig c, Json j) {
  c.httpsEnabled = switchOf(j, "httpsEnabled", c.tlsCertFile.length > 0);
  c.httpEnabled = switchOf(j, "httpEnabled", !c.httpsEnabled);
  auto chosen = "httpsPort" in j && !(j["httpsPort"].type == Json.Type.string && text(j, "httpsPort", "").strip.length == 0);
  c.httpsPort = chosen ? portOf(j, "httpsPort", c.httpsPort) : c.httpEnabled ? c.httpsPort : c.port;
}

private ushort portOf(Json j, string key, ushort fallback) {
  auto port = number(j, key, fallback);
  check(port >= 0 && port <= ushort.max, key, "must be between 1 and 65535, or 0 for a free one");
  return cast(ushort) port;
}

/// true or false, also as text; "" = fallback. Anything else stops the start: a typo must not open a port.
private bool switchOf(Json j, string key, bool fallback) {
  if (key !in j)
    return fallback;
  if (j[key].type == Json.Type.bool_)
    return j[key].get!bool;
  auto value = j[key].type == Json.Type.string ? j[key].get!string.strip.toLower : j[key].toString;
  check(["", "true", "false"].canFind(value), key, "must be true or false, not '" ~ value ~ "'");
  return value.length ? value == "true" : fallback;
}

private void between(string key, long value, long least, long most) {
  check(value >= least && value <= most, key, "must be between " ~ least.to!string ~ " and " ~ most.to!string);
}

void validateConfig(const TranslationConfig c) {
  void oneOf(string key, string value, const string[] allowed) {
    check(allowed.canFind(value), key, "must be one of " ~ allowed.join(", ") ~ ", not '" ~ value ~ "'");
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
  check(c.httpEnabled || c.httpsEnabled, "httpEnabled", "HTTP and HTTPS are both off: nobody could reach the service");
  check(!c.httpsEnabled || c.isDesktop || c.tlsCertFile.length, "tlsCertFile", "needed for HTTPS, with tlsKeyFile");
  check(!c.isDual || c.port == 0 || c.port != c.httpsPort, "httpsPort", "must differ from the port of HTTP");
  check((c.tlsCertFile.length > 0) == (c.tlsKeyFile.length > 0), "tlsKeyFile", "tlsCertFile and tlsKeyFile belong together");
  check(c.jwtSecret.length == 0 || c.jwtSecret.length >= 32, "jwtSecret", "must have at least 32 characters");
  between("maxRequestBytes", c.maxRequestBytes, 4096, 1L << 30);
  between("maxUploadBytes", c.maxUploadBytes, c.maxRequestBytes, 1L << 30);
  between("tokenTtlSeconds", c.tokenTtlSeconds, 60, 7 * 86_400);
  between("passwordIterations", c.passwordIterations, 1000, 10_000_000);
  check(isValidId(c.adminUser), "adminUser", "'" ~ c.adminUser ~ "' is not a valid user name");
  between("minPasswordLength", c.policy.minPasswordLength, 8, 128);
  between("jobIntervalSeconds", c.jobIntervalSeconds, 0, 86_400);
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
  if (j[key].type == Json.Type.string) // an environment variable without a number as default
    try
      return text(j, key, "").strip.to!long;
    catch (ConvException) { // refused below
    }
  if (j[key].type == Json.Type.float_)
    return cast(long) j[key].get!double;
  check(j[key].type != Json.Type.string, key, "'" ~ text(j, key, "") ~ "' is not a number");
  return fallback;
}

/// "a,b" or ["a", "b"]
private string[] list(Json j, string key, string[] fallback) @trusted {
  if (key !in j)
    return fallback;
  if (j[key].type == Json.Type.array)
    return j[key].get!(Json[]).filter!(v => v.type == Json.Type.string).map!(v => v.get!string).array;
  return text(j, key, "").splitter(",").map!(s => s.strip.idup).filter!(s => s.length > 0).array;
}

private bool flag(Json j, string key, bool fallback) {
  return key in j && j[key].type == Json.Type.bool_ ? j[key].get!bool : fallback;
}

///
unittest {
  Json[string] o;
  o["storage"] = "memory";
  o["port"] = 9001;
  o["odataPath"] = "odata/v4/th/";
  auto c = loadTranslationConfig(o, "/nonexistent");
  assert(c.port == 9001 && c.storage == "memory" && c.odataPath == "/odata/v4/th");
  assert(c.toMaskedJson()["port"].get!long == 9001);
  assert(c.httpEnabled && !c.httpsEnabled && c.providers.length == 4 && c.policy.limits.maxBatchSize == 100);
  assert(c.host == "127.0.0.1" && c.authMode == "jwt" && c.policy.providerTenant == "default");
  o["authMode"] = "open";
  o["requireAuthentication"] = true;
  o["adminPassword"] = "correct horse";
  c = loadTranslationConfig(o, "/nonexistent");
  assert(c.authMode == "jwt" && c.toMaskedJson()["adminPassword"].get!string == "***");
}

/// HTTP and HTTPS are switched on and off.
unittest {
  TranslationConfig load(Json[string] o, bool certificate = true) {
    if (certificate)
      foreach (key; ["tlsCertFile", "tlsKeyFile"])
        o[key] = Json("x.pem");
    return loadTranslationConfig(o, "/nonexistent");
  }

  bool refused(Json[string] o, string variable, bool certificate = true) {
    try
      load(o, certificate);
    catch (Exception e)
      return e.msg.startsWith("TRANSLATION_" ~ variable ~ ": ");
    return false;
  }

  auto on = Json("true"), off = Json(false);
  auto c = load(null);
  assert(!c.httpEnabled && c.httpsEnabled && c.httpsPort == 8096, "a certificate alone means HTTPS only, on the port");
  c = load(["httpEnabled": on]);
  assert(c.isDual && c.port == 8096 && c.httpsPort == 8443);
  c = load(["httpsEnabled": on]);
  assert(!c.httpEnabled && c.httpsEnabled, "HTTP is not opened without being asked for");
  c = load(["httpsEnabled": off]);
  assert(c.httpEnabled && !c.httpsEnabled, "the certificate may stay");
  c = load(["httpEnabled": off, "httpsPort": Json("9443")]);
  assert(!c.httpEnabled && c.httpsPort == 9443);
  assert(refused(["httpEnabled": off], "HTTP_ENABLED", false) && refused(["httpEnabled": off, "httpsEnabled": off], "HTTP_ENABLED"));
  assert(refused(["httpsEnabled": on], "TLS_CERT_FILE", false) && refused(["httpsEnabled": Json("yes")], "HTTPS_ENABLED"));
  assert(refused(["httpEnabled": on, "httpsPort": Json(8096)], "HTTPS_PORT") && refused(["httpsPort": Json("x")], "HTTPS_PORT"));
  c = load(["mode": Json("desktop"), "httpEnabled": off]);
  assert(c.httpEnabled && !c.httpsEnabled, "the window needs HTTP on the loopback");
}

/// Errors name the variable; bound services; the desktop.
unittest {
  string error(string key, Json value) {
    try
      loadTranslationConfig([key: value], "/nonexistent");
    catch (Exception e)
      return e.msg;
    return "";
  }

  assert(error("port", Json("abc")).startsWith("TRANSLATION_PORT: ") && error("port", Json(70_000)).length);
  assert(error("storage", Json("tape")).startsWith("TRANSLATION_STORAGE: "));
  assert(error("storage", Json("postgres")).startsWith("TRANSLATION_POSTGRES_URL: "));
  assert(error("providers", Json("babelfish")).startsWith("TRANSLATION_PROVIDERS: "));
  assert(error("defaultProvider", Json("babelfish")).startsWith("TRANSLATION_DEFAULT_PROVIDER: "));
  assert(error("jwtSecret", Json("short")).startsWith("TRANSLATION_JWT_SECRET: "));

  auto services = parseJsonString(`{"db": {"label": "postgresql-db", "tags": [], "credentials":
    {"username": "u", "password": "p@/", "hostname": "h", "port": "5432", "dbname": "d"}}}`);
  auto c = loadTranslationConfig(["storage": Json("postgres"), "services": services, "application": Json.emptyObject], "/nonexistent");
  assert(c.postgresUrl == "postgresql://u:p%40%2F@h:5432/d" && c.host == "0.0.0.0");

  c = loadTranslationConfig(["mode": Json("desktop"), "host": Json("0.0.0.0"), "desktopDataDir": Json("/x")], "/nonexistent");
  assert(c.isDesktop && c.host == "127.0.0.1" && c.port == 0 && c.storage == "sqlite" && c.sqliteFile == "/x/translation.db");
}

/// Secrets in a file are refused.
unittest {
  import std.exception : collectExceptionMsg;
  import std.file : mkdirRecurse, rmdirRecurse, tempDir, write;
  import std.path : buildPath;
  import std.uuid : randomUUID;

  auto dir = buildPath(tempDir, "uim-translation-" ~ randomUUID.toString);
  mkdirRecurse(dir);
  scope (exit)
    rmdirRecurse(dir);
  write(buildPath(dir, "default.json"), `{"adminPassword": "correct horse"}`);
  assert(collectExceptionMsg(loadTranslationConfig(null, dir)).startsWith("TRANSLATION_ADMIN_PASSWORD: "));
}
