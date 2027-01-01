/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// A file storage belongs to one process: a second one would overwrite
/// changes of the first. The lock ends with the process.
module uim.platform.translation.persistence.storages.lock;

import std.stdio : File, LockType;
import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.persistence;
import uim.platform.translation.ports;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

/// Keep the result as long as the file is in use.
File lockDataFile(string dataFile) @trusted {
  import std.file : exists, mkdirRecurse, setAttributes;
  import std.path : dirName;

  if (!exists(dirName(dataFile)))
    mkdirRecurse(dirName(dataFile));
  if (exists(dataFile))
    setAttributes(dataFile, 384); // rw-------: it holds password hashes
  auto f = File(dataFile ~ ".lock", "a");
  enforce(f.tryLock(LockType.readWrite), "'" ~ dataFile ~ "' is used by another process. Stop it first, or use the web console or API");
  if (exists(dataFile))
    setAttributes(dataFile, 384); // rw-------: it holds password hashes
  return f;
}
