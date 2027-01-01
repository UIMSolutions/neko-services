/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Files with data of the service.
module uim.platform.custom_domain.support.files;

import uim.platform.custom_domain.base;

mixin(ShowModule!());

@safe:

/// Writes a file that only the current user can read.
void writePrivateFile(string path, string content) @trusted {
  import core.sys.posix.sys.stat : chmod;
  import std.file : exists, mkdirRecurse;
  import std.path : dirName;
  import std.stdio : File;

  if (!exists(dirName(path)))
    mkdirRecurse(dirName(path));
  auto f = File(path, "wb");
  chmod(path.toStringz, 384); // rw-------
  f.rawWrite(content);
}

/// The text of a file; "-" is the standard input.
string readSource(string file) @trusted {
  import std.file : readText;
  import std.stdio : stdin;
  import std.typecons : Yes;

  return file == "-" ? stdin.byLineCopy(Yes.keepTerminator).join : readText(file);
}

/// "-" is the standard output.
void writeTarget(string file, string content) @trusted {
  import std.stdio : stdout;

  if (file == "-")
    stdout.rawWrite(content);
  else
    writePrivateFile(file, content);
}
