/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The login of the client between two commands.
module uim.platform.custom_domain.presentation.cli.remote.session;

import std.process : environment;
import vibe.data.json : Json, parseJsonString;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.support.files : writePrivateFile;

mixin(ShowModule!());

@safe:

struct ClientSession {
  string url;
  string token;
  string tenant;
  string user;

  /// The token belongs to one service: another one never gets it.
  string tokenFor(string address) const {
    return address == url ? token : "";
  }
}

/// $XDG_CONFIG_HOME/uim-custom-domain/session.json, readable for the user only.
string sessionFile() @trusted {
  import std.path : buildPath, expandTilde, isAbsolute;

  auto base = environment.get("XDG_CONFIG_HOME", "");
  return buildPath(base.length && isAbsolute(base) ? base : expandTilde("~/.config"), "uim-custom-domain", "session.json");
}

/// Empty if there is none.
ClientSession loadSession(string file = sessionFile) @trusted {
  import std.file : exists, readText;

  ClientSession s;
  if (!exists(file))
    return s;
  try {
    auto j = parseJsonString(readText(file));
    s = ClientSession(j["url"].get!string, j["token"].get!string, j["tenant"].get!string, j["user"].get!string);
  } catch (Exception) { // damaged: log in again
  }
  return s;
}

void saveSession(const ClientSession s, string file = sessionFile) {
  writePrivateFile(file, Json(["url": Json(s.url), "token": Json(s.token), "tenant": Json(s.tenant), "user": Json(s.user)]).toString);
}

void removeSession(string file = sessionFile) @trusted {
  import std.file : exists, remove;

  if (exists(file))
    remove(file);
}

/// From CUSTOM_DOMAIN_PASSWORD, the terminal (not shown) or the first line of the standard input.
string askPassword(string question, string variable = "CUSTOM_DOMAIN_PASSWORD") @trusted {
  import core.sys.posix.termios : ECHO, tcgetattr, TCSAFLUSH, tcsetattr, termios;
  import core.sys.posix.unistd : isatty;
  import std.stdio : readln, stderr;

  auto given = variable.length ? environment.get(variable, "") : "";
  if (given.length)
    return given;
  if (!isatty(0))
    return readln().chomp;
  termios before;
  tcgetattr(0, &before);
  auto silent = before;
  silent.c_lflag &= ~ECHO;
  stderr.write(question, ": ");
  stderr.flush();
  tcsetattr(0, TCSAFLUSH, &silent);
  scope (exit) {
    tcsetattr(0, TCSAFLUSH, &before);
    stderr.writeln();
  }
  return readln().chomp;
}

///
unittest {
  import std.file : getAttributes, tempDir;
  import std.path : buildPath;
  import std.uuid : randomUUID;

  auto file = buildPath(tempDir, "uim-cd-" ~ (() @trusted => randomUUID.toString)() ~ ".json");
  assert(loadSession(file) == ClientSession.init);
  auto s = ClientSession("https://a.example", "t", "acme", "ada");
  saveSession(s, file);
  assert(loadSession(file) == s && (getAttributes(file) & 63) == 0);
  assert(s.tokenFor("https://a.example") == "t" && s.tokenFor("https://b.example") == "");
  removeSession(file);
  assert(loadSession(file) == ClientSession.init);
}
