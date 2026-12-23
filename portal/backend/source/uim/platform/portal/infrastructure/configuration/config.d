/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Type-safe configuration: defaults in the struct → config/default.json → environment (highest priority).
/// Every field `fooBar` can be overridden by the environment variable `PORTAL_FOO_BAR`.
module uim.platform.portal.infrastructure.configuration.config;

import std.conv : to;
import std.file : exists, readText;
import std.process : environment;
import std.string : toUpper;
import std.ascii : isUpper;
import vibe.data.json : Json, parseJsonString;

@safe:

struct AppConfig {
  string serviceName = "UIM Portal";
  string host = "127.0.0.1";
  ushort port = 8090;
  string logLevel = "info";
  /// "file" (JSON collections + file system blobs under dataDir) or "memory".
  string storage = "file";
  string dataDir = "data/runtime";
  uint maxUploadMB = 25;
  string defaultLocale = "en";
  /// HS256 secret for REST tokens; empty = random per process start.
  string jwtSecret;
  uint jwtTtlMinutes = 60;
  string adminUser = "admin";
  /// Password of the first administrator; empty = random, printed once.
  string adminPassword;
  /// Both set = HTTPS.
  string tlsCertFile;
  string tlsKeyFile;

  /// Where the values came from, for the start-up log.
  string[] sources;

  ulong maxUploadBytes() const pure nothrow {
    return cast(ulong) maxUploadMB * 1024 * 1024;
  }

  bool tls() const pure nothrow {
    return tlsCertFile.length > 0 && tlsKeyFile.length > 0;
  }
}

/// `fooBar` → `PORTAL_FOO_BAR`.
string envName(string field) pure {
  string result = "PORTAL_";
  foreach (i, c; field) {
    if (c.isUpper && i > 0 && !field[i - 1].isUpper)
      result ~= '_';
    result ~= c;
  }
  return result.toUpper;
}

/// Load the configuration. `PORTAL_CONFIG` selects another file.
AppConfig loadConfig(string path = null) {
  AppConfig c;
  c.sources = ["defaults"];
  if (path.length == 0)
    path = environment.get("PORTAL_CONFIG", "config/default.json");
  if (path.exists) {
    applyJson(c, parseJsonString(() @trusted { return readText(path); }(), path));
    c.sources ~= path;
  }
  if (applyEnvironment(c, (string name) => environment.get(name)))
    c.sources ~= "environment";
  return c;
}

void applyJson(ref AppConfig c, Json json) {
  static foreach (name; fieldNames) {{
    auto v = json[name];
    if (v.type != Json.Type.undefined && v.type != Json.Type.null_) {
      alias F = typeof(__traits(getMember, c, name));
      static if (is(F == string))
        __traits(getMember, c, name) = v.get!string;
      else
        __traits(getMember, c, name) = v.to!long.to!F;
    }
  }}
}

/// True if any variable was set.
bool applyEnvironment(ref AppConfig c, scope string delegate(string) @safe lookup) {
  bool any;
  static foreach (name; fieldNames) {{
    auto v = lookup(envName(name));
    if (v !is null) {
      alias F = typeof(__traits(getMember, c, name));
      __traits(getMember, c, name) = v.to!F;
      any = true;
    }
  }}
  return any;
}

private enum fieldNames = () {
  string[] names;
  static foreach (i, F; typeof(AppConfig.tupleof)) {{
    enum m = __traits(identifier, AppConfig.tupleof[i]);
    static if (m != "sources" && (is(F == string) || is(F == ushort) || is(F == uint)))
      names ~= m;
  }}
  return names;
}();

///
unittest {
  assert(envName("maxUploadMB") == "PORTAL_MAX_UPLOAD_MB");
  assert(envName("dataDir") == "PORTAL_DATA_DIR");
  AppConfig c;
  applyJson(c, parseJsonString(`{"port": 9000, "host": "0.0.0.0", "unknown": 1}`));
  assert(c.port == 9000 && c.host == "0.0.0.0");
  string[string] env = ["PORTAL_PORT": "9100", "PORTAL_STORAGE": "memory"];
  assert(applyEnvironment(c, (string n) => n in env ? env[n] : null));
  assert(c.port == 9100 && c.storage == "memory");
  assert(c.maxUploadBytes == 25 * 1024 * 1024);
}
