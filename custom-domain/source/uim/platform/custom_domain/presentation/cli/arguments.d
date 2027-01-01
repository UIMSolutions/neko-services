/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The command line: which command, which operands.
module uim.platform.custom_domain.presentation.cli.arguments;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure.configuration;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

enum Command {
  start, /// the configured mode
  server,
  service,
  desktop,
  backup,
  restore,
  export_,
  import_,
  resetPassword,
  tlsFiles,
  help
}

struct Arguments {
  Command command;
  string file; /// "-" = standard input or output
  string tenant; /// "" = provider tenant; backup: the whole service
  string user;
  string resource; /// export, import: "" = all (JSON)
  bool overwrite;
}

enum string usage = `Usage: PROGRAM [COMMAND]        PROGRAM: neko-custom-domain-server, -service or -desktop

  server                          web console, REST and OData (default of -server)
  service                         REST and OData only (default of -service)
  desktop                         window for the current user (default of -desktop)
  backup FILE [TENANT]            write a backup of a tenant, or of the whole service
  restore FILE [TENANT]           replace the data by a backup of a tenant or the service
  export FILE [RESOURCE] [--tenant=ID]                 *.json, *.yaml or *.csv
  import FILE [RESOURCE] [--tenant=ID] [--overwrite]   *.json, *.yaml or *.csv
  reset-password USER [TENANT]    set a generated password and unlock the user
  tls-files DIRECTORY [TENANT]    write DOMAIN.crt, .key and .ca.crt of the active domains, for the
                                  server that terminates TLS; the files hold private keys
  help

FILE may be - for standard input or output. With the storage "file", stop the
server before using the other commands. They work on the storage itself; to work
with a running server use neko-custom-domain-cli. Settings: config/default.json and
CUSTOM_DOMAIN_* environment variables, see README.md.`;

/// Throws with a readable message.
Arguments parseArguments(const string[] args) {
  Arguments a;
  string[] operands;
  foreach (arg; args) {
    if (arg == "--help" || arg == "-h")
      return Arguments(Command.help);
    if (arg == "--overwrite")
      a.overwrite = true;
    else if (arg.startsWith("--tenant="))
      a.tenant = arg["--tenant=".length .. $];
    else if (arg.startsWith("-") && arg != "-")
      throw new Exception("Unknown option " ~ arg ~ "\n\n" ~ usage);
    else
      operands ~= arg;
  }
  if (operands.length == 0 && args.length == 0)
    return a;

  void take(Command command, size_t least, scope string*[] targets...) {
    a.command = command;
    auto given = operands[1 .. $];
    if (given.length < least || given.length > targets.length)
      throw new Exception("Wrong number of operands for " ~ operands[0] ~ "\n\n" ~ usage);
    foreach (i, v; given)
      *targets[i] = v;
  }

  switch (operands.length ? operands[0] : "") {
  case "server":
    take(Command.server, 0);
    break;
  case "service":
    take(Command.service, 0);
    break;
  case "desktop":
    take(Command.desktop, 0);
    break;
  case "backup":
    take(Command.backup, 1, &a.file, &a.tenant);
    break;
  case "restore":
    take(Command.restore, 1, &a.file, &a.tenant);
    break;
  case "export":
    take(Command.export_, 1, &a.file, &a.resource);
    break;
  case "import":
    take(Command.import_, 1, &a.file, &a.resource);
    break;
  case "reset-password":
    take(Command.resetPassword, 1, &a.user, &a.tenant);
    break;
  case "tls-files":
    take(Command.tlsFiles, 1, &a.file, &a.tenant);
    break;
  case "help":
    return Arguments(Command.help);
  default:
    throw new Exception("Unknown command " ~ (operands.length ? operands[0] : "") ~ "\n\n" ~ usage);
  }
  if ((a.command == Command.export_ || a.command == Command.import_) && formatOfFile(a.file) == DataFormat.csv && a.resource.length == 0)
    throw new Exception("A CSV file holds one resource: name it, for example: " ~ operands[0] ~ " " ~ a.file ~ " domains");
  return a;
}

///
unittest {
  import std.exception : assertThrown;

  assert(parseArguments([]).command == Command.start && parseArguments(["server"]).command == Command.server);
  assert(parseArguments(["backup", "b.json"]) == Arguments(Command.backup, "b.json"));
  assert(parseArguments(["import", "d.csv", "domains", "--tenant=acme", "--overwrite"]) == Arguments(Command.import_, "d.csv", "acme",
      "", "domains", true));
  assert(parseArguments(["tls-files", "/etc/proxy", "acme"]) == Arguments(Command.tlsFiles, "/etc/proxy", "acme"));
  assert(parseArguments(["server", "--help"]).command == Command.help);
  foreach (wrong; [["fly"], ["backup"], ["backup", "a", "b", "c"], ["server", "x"], ["--force"], ["--overwrite"], ["export", "d.csv"]])
    assertThrown(parseArguments(wrong));
}
