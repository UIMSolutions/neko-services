/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The commands of the client. Everything goes through the typed REST interface.
module uim.platform.custom_domain.presentation.cli.remote.commands;

import std.process : environment;
import std.stdio : stderr, writeln;
import vibe.data.json : Json;
import vibe.inet.url : URL;
import vibe.web.common : RestException;
import uim.platform.custom_domain.application.dtos : TenantSettingsInput;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain.enumerations.exchange : DataFormat, formatOfFile;
import uim.platform.custom_domain.presentation.cli.remote.arguments;
import uim.platform.custom_domain.presentation.cli.remote.output;
import uim.platform.custom_domain.presentation.cli.remote.records;
import uim.platform.custom_domain.presentation.cli.remote.session;
import uim.platform.custom_domain.presentation.rest;
import uim.platform.custom_domain.support.files;

mixin(ShowModule!());

@safe:

enum string defaultUrl = "http://127.0.0.1:8101";

/// Would a password or token travel readable through a network?
bool isReadableOnTheWay(string url) {
  auto u = URL(url);
  return u.schema == "http" && !["localhost", "127.0.0.1", "::1", "[::1]"].canFind(u.host);
}

/// The whole program. Returns its exit code.
int runClient(const string[] args) @trusted {
  import core.sys.posix.sys.stat : umask;
  import vibe.core.log : LogLevel, setLogLevel;

  umask(63); // 077: exports and the session are private
  setLogLevel(LogLevel.fatal); // the messages below say what happened
  try {
    auto a = parseClientArguments(args);
    if (a.command == "help") {
      writeln(clientUsage);
      return 0;
    }
    return execute(a);
  } catch (UsageException e) {
    stderr.writeln("neko-custom-domain-cli: ", e.msg, "\nSee: neko-custom-domain-cli --help");
    return 2;
  } catch (RestException e) {
    stderr.writeln("neko-custom-domain-cli: ", cellText(Json(errorText(e))), e.status == 401 ? "\nLog in with: neko-custom-domain-cli login" : "");
    return 1;
  } catch (Exception e) {
    stderr.writeln("neko-custom-domain-cli: ", e.msg);
    return 1;
  }
}

private int execute(ClientArguments a) @trusted {
  auto session = loadSession();
  auto url = a.option("url", environment.get("CUSTOM_DOMAIN_URL", session.url.length ? session.url : defaultUrl)).stripRight("/");
  ClientOptions o;
  o.token = environment.get("CUSTOM_DOMAIN_TOKEN", session.tokenFor(url));
  o.tenant = a.option("tenant", environment.get("CUSTOM_DOMAIN_TENANT", ""));
  o.caFile = a.option("ca-file", environment.get("CUSTOM_DOMAIN_CA_FILE", ""));
  o.language = a.option("language", environment.get("LANG", "en").findSplitBefore(".")[0].replace("_", "-"));
  if (o.language == "C" || o.language == "POSIX")
    o.language = "en";
  auto client = new CustomDomainClient(url, o);
  if (isReadableOnTheWay(url))
    stderr.writeln("Warning: ", url, " is not encrypted, others in the network can read passwords and data. Use https.");

  auto json = a.option("output") == "json";

  int show(Json record, string[] columns = null) {
    if (json)
      writeln(record.toPrettyString);
    else if (columns.length) {
      auto rows = record["items"].get!(Json[]);
      writeln(tableText(rows, columns));
      if (record["totalCount"].get!long > rows.length)
        stderr.writeln(rows.length, " of ", record["totalCount"].get!long, "; more with --skip and --top");
    } else
      writeln(recordText(record));
    return 0;
  }

  auto operands = a.operands;
  switch (a.command) {
  case "login":
    auto user = operands.length ? operands[0] : environment.get("CUSTOM_DOMAIN_USER", "admin");
    auto answer = client.login(user, askPassword("Password of " ~ user));
    saveSession(ClientSession(url, answer.access_token, answer.user.tenant, answer.user.id));
    stderr.writeln("Logged in as ", answer.user.id, ", tenant ", answer.user.tenant, ", for ", answer.expires_in / 60, " minutes");
    return 0;
  case "logout":
    if (session.url.length)
      saveSession(ClientSession(session.url)); // the address stays
    stderr.writeln("Logged out");
    return 0;
  case "whoami":
    return show(client.auth.me.toJson);
  case "password":
    auto current = askPassword("Current password");
    auto wanted = askPassword("New password", "");
    client.auth.changePassword(PasswordChange(current, wanted));
    stderr.writeln("Password changed");
    return 0;
  case "health":
    if (operands.length && operands[0] != "live" && operands[0] != "ready")
      throw new UsageException("health live or health ready");
    auto health = client.health(operands.length ? operands[0] : "");
    show(health.toJson);
    return health.status == "UP" ? 0 : 1;
  case "status":
    return show(client.api.statistics.toJson);
  case "list":
    ListOptions l;
    l.filter = a.option("filter");
    l.orderby = a.option("orderby");
    l.search = a.option("search");
    l.top = numberOf(a, "top", l.top);
    l.skip = numberOf(a, "skip", 0);
    auto records = recordsOf(client.api, operands[0]);
    return show(records.list(l), records.columns);
  case "get":
    return show(recordsOf(client.api, operands[0]).get(operands[1]));
  case "create":
    return show(recordsOf(client.api, operands[0]).create(operands[1 .. $]));
  case "update":
    return show(recordsOf(client.api, operands[0]).change(operands[1], operands[2 .. $]));
  case "delete":
    recordsOf(client.api, operands[0]).remove(operands[1]);
    stderr.writeln("Deleted");
    return 0;
  case "activate", "deactivate":
    return show(switched(client.api, a.command == "activate", operands));
  case "renew":
    return show(client.api.renewCertificate(operands[0]).toJson);
  case "check-dns":
    auto checked = client.api.checkDnsRecord(operands[0]);
    show(checked.toJson);
    return checked.validationStatus == "validated" ? 0 : 1;
  case "search":
    return show(client.api.search(operands.join(" ")).toJson, ["type", "id", "title", "description"]);
  case "notifications":
    return show(client.api.notifications.toJson, ["priority", "title", "description", "createdAt"]);
  case "export":
    writeTarget(operands[0], client.exportData(operands.length > 1 ? operands[1] : "", formatOfFile(operands[0])));
    return 0;
  case "import":
    auto report = client.importData(readSource(operands[0]), formatOfFile(operands[0]), operands.length > 1 ? operands[1] : "",
      a.has("overwrite"));
    if (json)
      show(report.toJson);
    else {
      writeln("Created ", report.created, ", changed ", report.updated, ", skipped ", report.skipped, ", refused ", report.problems.length);
      foreach (p; report.problems)
        writeln("  ", p.resource, ", row ", p.row, ": ", cellText(Json(p.message)));
    }
    return report.problems.length ? 1 : 0;
  case "backup":
    writeTarget(operands[0], client.backup(a.has("all")));
    return 0;
  case "restore":
    auto restored = client.restore(readSource(operands[0]));
    writeln("Restored ", restored.records, " records of ", restored.tenants, " tenant(s), backup of ", restored.createdAt);
    return 0;
  case "settings":
    return show(operands.length ? client.api.changeSettings(draftFrom!TenantSettingsInput(operands)).toJson : client.api.settings.toJson);
  case "unlock":
    return show(client.api.unlockUser(operands[0]).toJson);
  case "purge-logs":
    return show(client.api.logs.purge.toJson);
  default:
    assert(false, "parseClientArguments knows a command that is missing here: " ~ a.command);
  }
}

private uint numberOf(const ClientArguments a, string name, uint fallback) {
  try
    return a.option(name, fallback.to!string).to!uint;
  catch (ConvException)
    throw new UsageException("--" ~ name ~ " must be a number");
}

private Json switched(ICustomDomainApi api, bool on, const string[] operands) {
  auto id = operands[1];
  switch (operands[0]) {
  case "domain":
    if (operands.length > 2)
      throw new UsageException("activate domain has one id");
    return (on ? api.activateDomain(id) : api.deactivateDomain(id)).toJson;
  case "certificate":
    if (on && operands.length < 3)
      throw new UsageException("name the domains of the certificate: activate certificate ID DOMAIN...");
    return (on ? api.activateCertificate(id, ActivationBody(operands[2 .. $].dup)) : api.deactivateCertificate(id)).toJson;
  default:
    throw new UsageException("activate and deactivate work with: domain, certificate");
  }
}

///
unittest {
  assert(isReadableOnTheWay("http://domains.example.com") && !isReadableOnTheWay("http://127.0.0.1:8101")
      && !isReadableOnTheWay("https://domains.example.com"));
}
