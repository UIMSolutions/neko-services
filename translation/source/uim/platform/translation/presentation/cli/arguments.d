/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The command line: which command, which operands.
module uim.platform.translation.presentation.cli.arguments;

import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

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
  config,
  help
}

/// A wrong command line.
class UsageError : Exception {
  this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(message, file, line);
  }
}

struct Arguments {
  Command command;
  string file; /// "-" = standard input or output
  string tenant; /// "" = provider tenant; backup: the whole service
  string user;
  string resource; /// export, import: "" = all (JSON)
  bool overwrite;
}

enum string usage = `Usage: PROGRAM [COMMAND]        PROGRAM: neko-translation-server, -service or -desktop

  server                          web console, REST and OData (default of -server)
  service                         REST and OData only (default of -service)
  desktop                         window for the current user (default of -desktop)
  backup FILE [TENANT]            write a backup of a tenant, or of the whole service
  restore FILE [TENANT]           replace the data by a backup of a tenant or the service
  export FILE [RESOURCE] [--tenant=ID]                 *.json, *.yaml or *.csv
  import FILE [RESOURCE] [--tenant=ID] [--overwrite]   *.json, *.yaml or *.csv
  reset-password USER [TENANT]    set a generated password and unlock the user
  config                          the effective settings, without secrets
  help

FILE may be - for standard input or output. With the storage "file", stop the
server before using the other commands. They work on the storage itself; to work
with a running server use neko-translation-cli. Settings: config/default.json and
TRANSLATION_* environment variables, see README.md.`;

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
      throw new UsageError("Unknown option " ~ arg ~ "\n\n" ~ usage);
    else
      operands ~= arg;
  }
  if (operands.length == 0 && args.length == 0)
    return a;

  void take(Command command, size_t least, scope string*[] targets...) {
    a.command = command;
    auto given = operands[1 .. $];
    if (given.length < least || given.length > targets.length)
      throw new UsageError("Wrong number of operands for " ~ operands[0] ~ "\n\n" ~ usage);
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
  case "config":
    take(Command.config, 0);
    break;
  case "help":
    return Arguments(Command.help);
  default:
    throw new UsageError("Unknown command " ~ (operands.length ? operands[0] : "") ~ "\n\n" ~ usage);
  }
  if ((a.command == Command.export_ || a.command == Command.import_) && formatOfFile(a.file) == DataFormat.csv && a.resource.length == 0)
    throw new UsageError("A CSV file holds one resource: name it, for example: " ~ operands[0] ~ " " ~ a.file ~ " projects");
  return a;
}

///
unittest {
  import std.exception : assertThrown;

  assert(parseArguments([]).command == Command.start && parseArguments(["server"]).command == Command.server);
  assert(parseArguments(["backup", "b.json"]) == Arguments(Command.backup, "b.json"));
  assert(parseArguments(["import", "d.csv", "projects", "--tenant=acme", "--overwrite"]) == Arguments(Command.import_, "d.csv", "acme",
      "", "projects", true));
  assert(parseArguments(["server", "--help"]).command == Command.help);
  foreach (wrong; [["fly"], ["backup"], ["backup", "a", "b", "c"], ["server", "x"], ["--force"], ["--overwrite"], ["export", "d.csv"]])
    assertThrown(parseArguments(wrong));
}
