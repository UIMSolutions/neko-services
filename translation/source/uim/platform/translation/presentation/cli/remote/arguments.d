/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The command line of the client.
module uim.platform.translation.presentation.cli.remote.arguments;

import uim.platform.translation.base;

mixin(ShowModule!());

@safe:

enum string clientUsage = `Usage: neko-translation-cli COMMAND [OPERANDS] [OPTIONS]

Session
  login [USER]                     asks for the password (or TRANSLATION_PASSWORD, or standard input)
  logout | whoami | password       password: change the own one
  health [live|ready]              exit code 1 if the service is down
  status                           key figures of the tenant

Translate    languages as codes: en, de, fr, ja
  translate TEXT... --from=CODE --to=CODE        [--provider=] [--domain=] [--text-type=]
  translate-document FILE --from=CODE --to=CODE  [--provider=] [--domain=] [--content-type=] [--out=FILE]

Projects     PROJECT: id or name
  activate | archive | reopen PROJECT
  translate-project PROJECT                      [--force] also what is translated already
  import-texts PROJECT FILE.properties           [--text-type=]
  export-texts PROJECT LANGUAGE                  [--out=FILE.properties]
  translate-text ID | set-translation ID LANGUAGE TEXT | review ID [LANGUAGE]

Jobs
  process ID | cancel ID | retry ID | process-jobs [--limit=N]

Records      RESOURCE: projects texts glossaries company-mltrs jobs languages domains text-types providers
                       tenants users roles logs
  list RESOURCE                    [--filter="status eq 'active'"] [--search=TEXT] [--orderby=NAME] [--top=N] [--skip=N]
  get RESOURCE ID
  create RESOURCE NAME=VALUE...    a list: a,b   the content of a file: content=@letter.txt
  update RESOURCE ID NAME=VALUE...
  delete RESOURCE ID
  search TEXT | notifications

Data         FILE: *.json, *.yaml or *.csv; - for standard input or output (JSON)
  export FILE [RESOURCE]           projects, texts or glossaries
  import FILE [RESOURCE]           [--overwrite]; exit code 1 if rows were refused
  backup FILE                      [--all] the whole service instead of the tenant
  restore FILE                     replaces the data

Administration
  settings [NAME=VALUE...]         defaultLanguage, defaultProvider, logRetentionDays
  unlock USER | purge-logs

Options
  --url=URL          address of the server or service        TRANSLATION_URL, else that of the login
  --tenant=ID        tenant of the login                     TRANSLATION_TENANT
  --output=json      instead of a table
  --ca-file=FILE     trusted authorities for HTTPS (PEM)     TRANSLATION_CA_FILE
  --language=CODE    of the messages                         LANG
  TRANSLATION_TOKEN is used instead of the login, for example in pipelines.

Exit codes: 0 done, 1 refused or failed, 2 wrong command line`;

/// A wrong command line.
class UsageException : Exception {
  this(string message) {
    super(message);
  }
}

struct ClientArguments {
  string command;
  string[] operands;
  string[string] options; /// without the two dashes; a switch has the value "true"

  string option(string name, string fallback = "") const {
    return options.get(name, fallback);
  }

  bool has(string name) const {
    return option(name) == "true";
  }
}

private struct Shape {
  size_t least, most;
  string[] options;
}

private enum size_t any = size_t.max;
private immutable string[] switches = ["overwrite", "all", "force"];
private immutable string[] generalOptions = ["url", "tenant", "output", "ca-file", "language"];

private Shape[string] shapes() {
  auto translation = ["from", "to", "provider", "domain"];
  return [
    "login": Shape(0, 1), "logout": Shape(), "whoami": Shape(), "password": Shape(), "health": Shape(0, 1), "status": Shape(),
    "list": Shape(1, 1, ["filter", "search", "orderby", "top", "skip"]), "get": Shape(2, 2), "create": Shape(2, any),
    "update": Shape(3, any), "delete": Shape(2, 2), "activate": Shape(1, 1), "archive": Shape(1, 1), "reopen": Shape(1, 1),
    "translate": Shape(1, any, translation ~ "text-type"), "translate-document": Shape(1, 1, translation ~ ["content-type", "out"]),
    "translate-project": Shape(1, 1, ["force"]), "import-texts": Shape(2, 2, ["text-type"]), "export-texts": Shape(2, 2, ["out"]),
    "translate-text": Shape(1, 1), "set-translation": Shape(3, 3), "review": Shape(1, 2), "process": Shape(1, 1), "cancel": Shape(1, 1),
    "retry": Shape(1, 1), "process-jobs": Shape(0, 0, ["limit"]), "search": Shape(1, any),
    "notifications": Shape(), "export": Shape(1, 2), "import": Shape(1, 2, ["overwrite"]), "backup": Shape(1, 1, ["all"]),
    "restore": Shape(1, 1), "settings": Shape(0, any), "unlock": Shape(1, 1), "purge-logs": Shape()
  ];
}

/// Throws UsageException. No arguments or --help: the command "help".
ClientArguments parseClientArguments(const string[] args) {
  ClientArguments a;
  bool onlyOperands;
  foreach (arg; args) {
    if (!onlyOperands && arg == "--") {
      onlyOperands = true;
      continue;
    }
    if (!onlyOperands && (arg == "--help" || arg == "-h"))
      return ClientArguments("help");
    if (!onlyOperands && arg.startsWith("-") && arg != "-") {
      auto sign = arg.indexOf('=');
      auto name = arg[0 .. sign < 0 ? $ : sign].stripLeft("-");
      if (sign < 0 && !switches.canFind(name))
        throw new UsageException("the option " ~ arg ~ " needs a value: " ~ arg ~ "=…");
      if (sign >= 0 && switches.canFind(name))
        throw new UsageException("the option --" ~ name ~ " has no value");
      a.options[name] = sign < 0 ? "true" : arg[sign + 1 .. $];
    } else if (a.command.length == 0)
      a.command = arg;
    else
      a.operands ~= arg;
  }
  if (a.command.length == 0 || a.command == "help")
    return ClientArguments("help");
  auto shape = a.command in shapes;
  if (shape is null)
    throw new UsageException("unknown command '" ~ a.command ~ "'");
  if (a.operands.length < shape.least || a.operands.length > shape.most)
    throw new UsageException("wrong number of operands for " ~ a.command);
  foreach (name; a.options.byKey)
    if (!generalOptions.canFind(name) && !shape.options.canFind(name))
      throw new UsageException("unknown option --" ~ name ~ " of " ~ a.command);
  if (a.command.startsWith("translate") && shape.options.canFind("from"))
    foreach (name; ["from", "to"])
      if (a.option(name).length == 0)
        throw new UsageException(a.command ~ " needs --from=CODE and --to=CODE");
  if (!["", "json", "table"].canFind(a.option("output")))
    throw new UsageException("--output must be json or table");
  return a;
}

///
unittest {
  import std.exception : assertThrown;

  auto a = parseClientArguments(["list", "projects", "--filter=status eq 'active'", "--output=json"]);
  assert(a.command == "list" && a.operands == ["projects"] && a.option("filter") == "status eq 'active'");
  assert(parseClientArguments([]).command == "help" && parseClientArguments(["list", "-h"]).command == "help");
  assert(parseClientArguments(["import", "-", "--overwrite"]).has("overwrite"));
  assert(parseClientArguments(["search", "--", "--x"]).operands == ["--x"]);
  foreach (wrong; [
      ["fly"], ["list"], ["get", "projects"], ["whoami", "x"], ["list", "projects", "--all"], ["list", "projects", "--top"],
      ["status", "--output=xml"], ["backup", "b.json", "--all=yes"],
      ["translate", "Save", "--to=de"], ["translate", "--from=en", "--to=de"]
    ])
    assertThrown!UsageException(parseClientArguments(wrong));
}
