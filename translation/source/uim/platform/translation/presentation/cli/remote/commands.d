/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The commands of the client. Everything goes through the typed REST interface.
module uim.platform.translation.presentation.cli.remote.commands;

import std.process : environment;
import std.stdio : stderr, writeln;
import vibe.data.json : Json;
import vibe.inet.url : URL;
import vibe.web.common : RestException;
import uim.platform.translation.application.dtos : ProjectTextInput, TenantSettingsInput;
import uim.platform.translation.base;
import uim.platform.translation.domain.enumerations.exchange : DataFormat, formatOfFile;
import uim.platform.translation.presentation.cli.remote.arguments;
import uim.platform.translation.presentation.cli.remote.output;
import uim.platform.translation.presentation.cli.remote.properties;
import uim.platform.translation.presentation.cli.remote.records;
import uim.platform.translation.presentation.cli.remote.session;
import uim.platform.translation.presentation.rest;
import uim.platform.translation.support.files;

mixin(ShowModule!());

@safe:

enum string defaultUrl = "http://127.0.0.1:8096";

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
    stderr.writeln("neko-translation-cli: ", e.msg, "\nSee: neko-translation-cli --help");
    return 2;
  } catch (RestException e) {
    stderr.writeln("neko-translation-cli: ", cellText(Json(errorText(e))), e.status == 401 ? "\nLog in with: neko-translation-cli login" : "");
    return 1;
  } catch (Exception e) {
    stderr.writeln("neko-translation-cli: ", e.msg);
    return 1;
  }
}

private int execute(ClientArguments a) @trusted {
  auto session = loadSession();
  auto url = a.option("url", environment.get("TRANSLATION_URL", session.url.length ? session.url : defaultUrl)).stripRight("/");
  ClientOptions o;
  o.token = environment.get("TRANSLATION_TOKEN", session.tokenFor(url));
  o.tenant = a.option("tenant", environment.get("TRANSLATION_TENANT", ""));
  o.caFile = a.option("ca-file", environment.get("TRANSLATION_CA_FILE", ""));
  o.language = a.option("language", environment.get("LANG", "en").findSplitBefore(".")[0].replace("_", "-"));
  if (o.language == "C" || o.language == "POSIX")
    o.language = "en";
  auto client = new TranslationClient(url, o);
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
    auto user = operands.length ? operands[0] : environment.get("TRANSLATION_USER", "admin");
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
  case "translate":
    auto r = client.api.translate(TextsBody(a.option("from"), a.option("to"), operands, a.option("provider"), a.option("domain"),
        a.option("text-type")));
    if (json)
      return show(r.toJson);
    writeln(tableText(r.toJson["translations"].get!(Json[]), ["sourceText", "translatedText", "qualityScore", "glossaryHits",
        "truncationRisk"]));
    return 0;
  case "translate-document":
    auto r = client.api.translateDocument(DocumentBody(a.option("from"), a.option("to"), readSource(operands[0]),
        a.option("content-type", contentTypeOf(operands[0])), a.option("provider"), a.option("domain")));
    if (json)
      return show(r.toJson);
    writeTarget(a.option("out", "-"), r.translatedContent);
    return 0;
  case "activate":
    return show(client.api.activateProject(projectId(client.api, operands[0])).toJson);
  case "archive":
    return show(client.api.archiveProject(projectId(client.api, operands[0])).toJson);
  case "reopen":
    return show(client.api.reopenProject(projectId(client.api, operands[0])).toJson);
  case "translate-project":
    return show(client.api.translateProject(projectId(client.api, operands[0]), a.has("force")).toJson);
  case "translate-text":
    return show(client.api.translateText(operands[0]).toJson);
  case "set-translation":
    return show(client.api.setTranslation(operands[0], operands[1], operands[2]).toJson);
  case "review":
    return show(client.api.reviewText(operands[0], operands.length > 1 ? operands[1] : "").toJson);
  case "import-texts":
    return show(importTexts(client.api, projectId(client.api, operands[0]), readProperties(readSource(operands[1])),
        a.option("text-type", "uiText")));
  case "export-texts":
    auto lines = textsOf(client.api, projectId(client.api, operands[0])).map!((t) {
      auto translated = t.translation(operands[1]);
      return propertiesLine(t.name, translated.length ? translated : t.sourceText); // the source if there is none
    }).join;
    writeTarget(a.option("out", "-"), lines);
    return 0;
  case "process":
    return show(client.api.processJob(operands[0]).toJson);
  case "cancel":
    return show(client.api.cancelJob(operands[0]).toJson);
  case "retry":
    return show(client.api.retryJob(operands[0]).toJson);
  case "process-jobs":
    return show(client.api.processJobs(numberOf(a, "limit", 0)).toJson);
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

/// Create or change the texts of a project from key=value lines.
private Json importTexts(ITranslationApi api, string project, const string[2][] entries, string textType) {
  TextRow[string] known;
  foreach (t; textsOf(api, project))
    known[t.name] = t;
  long created, updated;
  foreach (e; entries) {
    if (auto t = e[0] in known) {
      if (t.sourceText == e[1])
        continue;
      *t = api.texts.change(t.id, Draft!ProjectTextInput().set!"sourceText"(e[1]));
      updated++;
    } else {
      known[e[0]] = api.texts.create(draftOf(ProjectTextInput(project, e[0], e[1], textType)));
      created++;
    }
  }
  return Json(["created": Json(created), "updated": Json(updated), "unchanged": Json(cast(long) entries.length - created - updated)]);
}

private string contentTypeOf(string file) {
  foreach (t; [[".json", "application/json"], [".properties", "text/x-java-properties"], [".md", "text/markdown"], [".html", "text/html"]])
    if (file.toLower.endsWith(t[0]))
      return t[1];
  return "text/plain";
}

///
unittest {
  assert(isReadableOnTheWay("http://translation.example.com") && !isReadableOnTheWay("http://127.0.0.1:8096")
      && !isReadableOnTheWay("https://translation.example.com"));
  assert(contentTypeOf("A.JSON") == "application/json" && contentTypeOf("-") == "text/plain");
}
