/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.presentation.cli.commands;

import std.algorithm.searching : maxElement;
import std.file : exists, mkdirRecurse, readText, remove, setAttributes, write;
import std.path : buildPath, dirName, extension, expandTilde;
import std.process : environment;
import std.stdio : stderr, stdin, stdout;
import vibe.web.common : RestException;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;
import neko.services.auditlog.infrastructure.configuration;
import neko.services.auditlog.presentation.rest;
import neko.services.auditlog.presentation.cli;

@safe:

enum string cliHelp = `neko-auditlog-cli - command line client of the audit log service

Usage: neko-auditlog-cli <command> [options]

  login --tenant T --user U       sign in; the password comes from AL_PASSWORD, --password-stdin or a prompt
  logout | me | health | stats
  logs list [--category C] [--from TIME] [--to TIME] [--limit N] [--offset N]
  logs get ID
  logs write --category C --message M [--severity S] [--action A] [--outcome O] [--object-type T] [--object-id I]
  security list | security write --event E [--user U] [--ip A] [--outcome O]
  data-access list | data-access write --subject S [--type T] [--id I] [--purpose P]
  config-changes list | config-changes write --type T [--id I] [--reason R]
  retention list | create --name N --days D [--default] | delete ID | run
  settings show | settings set KEY=VALUE ...
  export COLLECTION [--format json|yaml|csv] [--from TIME] [--to TIME] [--out FILE]
  import COLLECTION FILE [--format F] [--dry-run]
  backup [--out FILE]
  restore FILE --yes [--accept-other-tenant]
  users list | create --name N [--roles R,R] | delete ID
  roles list
  tenants list | create --id I [--name N] --admin U | activate ID | deactivate ID

COLLECTION: audit_logs, security_events, data_access_logs, config_change_logs, retention_policies
TIME:       2027-01-31 or 2027-01-31T12:00:00Z

Options:
  --url URL      service address (AL_URL, default: that of the last login, then http://127.0.0.1:8085)
  --token TOKEN  session token or JWT (AL_TOKEN, default: that of the last login)
  --lang L       language of messages: en, fr, ja
  --json         print JSON
`;

/// Talks to a server or service through the REST client only.
class AuditLogCli {
  private CliArgs args;
  private AuditLogClient client;
  private string url;

  /// Exit code: 0 success, 1 failure, 2 wrong usage.
  int run(const string[] argv) {
    try {
      args = CliArgs.parse(argv);
      if (args.positional.length == 0 || args.flag("help") || args.arg(0) == "help") {
        say(cliHelp);
        return args.positional.length || args.flag("help") ? 0 : 2;
      }
      connect();
      execute();
      return 0;
    } catch (CliUsageError e) {
      complain(e.msg ~ "\nTry: neko-auditlog-cli help");
      return 2;
    } catch (RestException e) {
      complain(e.status == 401 ? e.msg ~ "\nSign in with: neko-auditlog-cli login" : e.msg);
      return 1;
    } catch (Exception e) {
      complain(e.msg);
      return 1;
    }
  }

  private void connect() {
    auto saved = loadLogin();
    url = args.opt("url", environment.get("AL_URL", fieldString(saved, "url", "http://127.0.0.1:8085")));
    auto token = args.opt("token", environment.get("AL_TOKEN", ""));
    // A saved token goes only to the service that issued it
    if (token.length == 0 && fieldString(saved, "url") == url)
      token = fieldString(saved, "token");
    client = new AuditLogClient(url, token);
    client.language = args.opt("lang", environment.get("LANG", "en"))[0 .. min(2, $)];
  }

  private void execute() {
    auto api = client.api;
    auto command = args.arg(0);
    auto action = args.arg(1);
    switch (command) {
    case "login":
      return login();
    case "logout":
      client.logout();
      () @trusted { if (loginFile.exists) remove(loginFile); }();
      return say("Signed out\n");
    case "me":
      return show(api.me);
    case "health":
      return sayJson(api.health);
    case "stats":
      return show(api.statistics);
    case "logs":
      return logs(action);
    case "security":
      if (action == "write")
        return show(api.writeSecurityEvent(securityRecord));
      return list(action, () => api.listSecurityEvents(args.intOpt("limit", 100), args.intOpt("offset", 0)),
        ["timestamp", "eventType", "userName", "ipAddress", "outcome"]);
    case "data-access":
      if (action == "write")
        return show(api.writeDataAccess(accessRecord));
      return list(action, () => api.listDataAccess(args.intOpt("limit", 100), args.intOpt("offset", 0)),
        ["timestamp", "accessedBy", "dataSubject", "dataObjectType", "purpose"]);
    case "config-changes":
      if (action == "write")
        return show(api.writeConfigChange(changeRecord));
      return list(action, () => api.listConfigChanges(args.intOpt("limit", 100), args.intOpt("offset", 0)),
        ["timestamp", "changedBy", "configType", "configObjectId", "reason"]);
    case "retention":
      return retention(action);
    case "settings":
      return settings(action);
    case "export":
      auto f = api.exportData(args.requireArg(1, "COLLECTION"), args.opt("format", "json"), args.opt("from"), args.opt("to"));
      return save(f.content, "%s records".format(f.records));
    case "import":
      return importFile();
    case "backup":
      return save(api.createBackup.toString, "Backup");
    case "restore":
      auto file = args.requireArg(1, "FILE");
      if (!args.flag("yes"))
        throw new CliUsageError("restore replaces all data of the tenant, confirm with --yes");
      return show(api.restoreBackup(parseJsonString(readFile(file)), args.flag("accept-other-tenant")));
    case "users":
      return users(action);
    case "roles":
      return list(action, () => api.listRoles, ["name", "builtin", "permissions"]);
    case "tenants":
      return tenants(action);
    default:
      throw new CliUsageError("unknown command: " ~ command);
    }
  }

  private void login() {
    auto tenant = args.opt("tenant", environment.get("AL_TENANT", "default"));
    auto user = args.requireOpt("user");
    auto reply = client.login(tenant, user, password("AL_PASSWORD"));
    auto j = Json.emptyObject;
    j["url"] = url;
    j["token"] = reply.token;
    () @trusted {
      import std.conv : octal;

      mkdirRecurse(loginFile.dirName);
      write(loginFile, "");
      setAttributes(loginFile, octal!600); // before the token is in it
      write(loginFile, j.toString);
    }();
    say("Signed in as %s in tenant %s until %s\n".format(reply.user.userName, reply.user.tenant, reply.expiresAt));
  }

  private void logs(string action) {
    auto api = client.api;
    switch (action) {
    case "get":
      return show(api.getLog(args.requireArg(2, "ID")));
    case "write":
      LogRecord r;
      r.category = args.requireOpt("category");
      r.message = args.requireOpt("message");
      r.severity = args.opt("severity", "info");
      r.action = args.opt("action");
      r.outcome = args.opt("outcome", "success");
      r.objectType = args.opt("object-type");
      r.objectId = args.opt("object-id");
      r.correlationId = args.opt("correlation-id");
      return show(api.writeLog(r));
    default:
      list(action, () => api.listLogs(args.opt("category"), args.opt("from"), args.opt("to"),
          args.intOpt("limit", 100), args.intOpt("offset", 0)),
        ["id", "timestamp", "severity", "category", "message"]);
    }
  }

  private SecurityRecord securityRecord() {
    SecurityRecord r;
    r.eventType = args.requireOpt("event");
    r.userName = args.opt("user");
    r.ipAddress = args.opt("ip");
    r.outcome = args.opt("outcome", "success");
    return r;
  }

  private AccessRecord accessRecord() {
    AccessRecord r;
    r.dataSubject = args.requireOpt("subject");
    r.dataObjectType = args.opt("type");
    r.dataObjectId = args.opt("id");
    r.purpose = args.opt("purpose");
    r.channel = "cli";
    return r;
  }

  private ChangeRecord changeRecord() {
    ChangeRecord r;
    r.configType = args.requireOpt("type");
    r.configObjectId = args.opt("id");
    r.reason = args.opt("reason");
    return r;
  }

  private void retention(string action) {
    auto api = client.api;
    switch (action) {
    case "create":
      PolicyRecord p;
      p.name = args.requireOpt("name");
      p.retentionDays = args.intOpt("days", 90);
      p.categories = args.listOpt("categories");
      p.isDefault = args.flag("default");
      return show(api.createPolicy(p));
    case "delete":
      api.deletePolicy(args.requireArg(2, "ID"));
      return say("Deleted\n");
    case "run":
      return show(api.enforceRetention);
    default:
      list(action, () => api.listPolicies, ["id", "name", "retentionDays", "status", "isDefault"]);
    }
  }

  private void settings(string action) {
    if (action != "set") {
      if (action.length && action != "show")
        throw new CliUsageError("unknown action: " ~ action);
      return show(client.api.getConfig);
    }
    auto json = serializeToJson(client.api.getConfig);
    if (args.positional.length < 3)
      throw new CliUsageError("missing argument: KEY=VALUE");
    foreach (pair; args.positional[2 .. $]) {
      auto eq = pair.indexOf('=');
      auto key = eq > 0 ? pair[0 .. eq] : pair;
      if (eq <= 0 || key !in json || key == "id")
        throw new CliUsageError("unknown setting: " ~ pair);
      auto value = pair[eq + 1 .. $];
      if (json[key].type == Json.Type.bool_)
        json[key] = value.to!bool;
      else if (json[key].type == Json.Type.int_)
        json[key] = value.to!long;
      else if (json[key].type == Json.Type.array)
        json[key] = stringsToJson(value.split(",").map!(s => s.strip).filter!(s => s.length > 0).array);
      else
        json[key] = value;
    }
    client.api.saveConfig(deserializeJson!ConfigRecord(json));
    show(client.api.getConfig);
  }

  private void importFile() {
    auto collection = args.requireArg(1, "COLLECTION");
    auto file = args.requireArg(2, "FILE");
    auto format = args.opt("format", file.extension.length ? file.extension[1 .. $] : "json");
    auto report = client.api.importData(collection, format == "yml" ? "yaml" : format, readFile(file), args.flag("dry-run"));
    show(report);
    if (report.errors.length)
      throw new AuditLogException("Nothing was imported");
  }

  private void users(string action) {
    switch (action) {
    case "create":
      UserRecord u;
      u.userName = args.requireOpt("name");
      u.displayName = args.opt("display-name");
      u.email = args.opt("email");
      u.roles = args.listOpt("roles");
      u.password = password("AL_NEW_PASSWORD");
      return show(client.api.createUser(u));
    case "delete":
      client.api.deleteUser(args.requireArg(2, "ID"));
      return say("Deleted\n");
    default:
      list(action, () => client.api.listUsers, ["id", "userName", "displayName", "roles", "active"]);
    }
  }

  private void tenants(string action) {
    switch (action) {
    case "create":
      return show(client.api.createTenant(args.requireOpt("id"), args.opt("name"), args.requireOpt("admin"),
          password("AL_NEW_PASSWORD")));
    case "activate", "deactivate":
      client.api.setTenantActive(args.requireArg(2, "ID"), action == "activate");
      return say("Saved\n");
    default:
      list(action, () => client.api.listTenants, ["id", "name", "active"]);
    }
  }

  // ── Input and output ──────────────────────────────────────────────────

  /// Passwords never come as an option: other users could see them in the process list.
  private string password(string variable) @trusted {
    auto fromEnvironment = environment.get(variable, "");
    if (fromEnvironment.length)
      return fromEnvironment;
    if (args.flag("password-stdin"))
      return stdin.readln().stripRight("\r\n");

    import core.sys.posix.termios : ECHO, tcgetattr, tcsetattr, TCSANOW, termios;
    import core.sys.posix.unistd : isatty;

    if (!isatty(0))
      throw new CliUsageError("no password: set " ~ variable ~ " or use --password-stdin");
    termios old;
    tcgetattr(0, &old);
    auto silent = old;
    silent.c_lflag &= ~ECHO;
    stderr.write("Password: ");
    tcsetattr(0, TCSANOW, &silent);
    scope (exit) {
      tcsetattr(0, TCSANOW, &old);
      stderr.writeln();
    }
    return stdin.readln().stripRight("\r\n");
  }

  private static string loginFile() {
    return buildPath(environment.get("XDG_CONFIG_HOME", expandTilde("~/.config")), "neko-auditlog", "cli.json");
  }

  private static Json loadLogin() {
    if (!loginFile.exists)
      return Json.emptyObject;
    try
      return parseJsonString(readFile(loginFile));
    catch (Exception)
      return Json.emptyObject;
  }

  private static string readFile(string path) @trusted {
    return readText(path);
  }

  private void save(string content, string what) {
    auto file = args.opt("out");
    if (file.length == 0)
      return say(content ~ "\n");
    () @trusted {
      import std.conv : octal;

      write(file, "");
      setAttributes(file, octal!600); // audit data and password hashes
      write(file, content);
    }();
    say("%s written to %s\n".format(what, file));
  }

  private void list(P)(string action, P delegate() @safe load, string[] columns) {
    if (action.length && action != "list")
      throw new CliUsageError("unknown action: " ~ action);
    auto page = load();
    auto json = serializeToJson(page);
    if (args.flag("json"))
      return sayJson(json);
    string[][] rows = [columns];
    foreach (Json item; json["items"].byValue)
      rows ~= columns.map!(c => cellText(item[c])).array;
    say(layout(rows) ~ "%s of %s\n".format(rows.length - 1, page.totalCount));
  }

  private void show(T)(T value) {
    auto json = serializeToJson(value);
    if (args.flag("json"))
      return sayJson(json);
    string[][] rows;
    foreach (string key, Json v; json.byKeyValue)
      rows ~= [key, cellText(v)];
    say(layout(rows));
  }

  /// Log data can hold control characters that would steer the terminal.
  private static string cellText(Json value) {
    import std.uni : isControl;

    string text;
    if (value.type == Json.Type.string)
      text = value.get!string;
    else if (value.type == Json.Type.array)
      text = value.get!(Json[]).map!(v => v.type == Json.Type.string ? v.get!string : v.toString).join(", ");
    else
      text = value.toString;
    return text.map!(c => isControl(c) ? ' ' : c).to!string;
  }

  private static string layout(string[][] rows) {
    import std.uni : byGrapheme;
    import std.range : walkLength, repeat;

    if (rows.length == 0)
      return "";
    size_t[] widths = rows[0].map!(c => 0UL).array;
    foreach (row; rows)
      foreach (i, cell; row)
        widths[i] = max(widths[i], cell.byGrapheme.walkLength);
    string text;
    foreach (row; rows) {
      string line;
      foreach (i, cell; row)
        line ~= cell ~ ' '.repeat(widths[i] - cell.byGrapheme.walkLength + 2).to!string;
      text ~= line.stripRight ~ "\n";
    }
    return text;
  }

  private static void say(string text) @trusted {
    stdout.write(text);
  }

  private static void sayJson(Json json) {
    say(json.toPrettyString ~ "\n");
  }

  private static void complain(string text) @trusted {
    stderr.writeln("Error: ", text);
  }
}
