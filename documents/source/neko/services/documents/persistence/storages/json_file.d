/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.documents.persistence.storages.json_file;

import std.file : exists, mkdirRecurse, readText, rename, write;
import std.path : buildPath;
import neko.services.documents.ports.storages;

@safe:

/// One JSON file per collection in `directory`. Writes are atomic
/// (temporary file + rename) so a crash never leaves a truncated snapshot.
class JsonFileSnapshotStorage : ISnapshotStorage {
  private string directory;

  this(string directory) {
    this.directory = directory;
    if (!directory.exists)
      mkdirRecurse(directory);
  }

  bool load(string collection, out string content) @trusted {
    auto file = path(collection);
    if (!file.exists)
      return false;
    content = readText(file);
    return true;
  }

  void store(string collection, string content) @trusted {
    auto file = path(collection);
    auto tmp = file ~ ".tmp";
    write(tmp, content);
    rename(tmp, file);
  }

  string location() const {
    return directory;
  }

  private string path(string collection) const {
    return buildPath(directory, collection ~ ".json");
  }
}

///
unittest {
  import std.file : tempDir, rmdirRecurse;
  import std.uuid : randomUUID;

  auto dir = buildPath(tempDir, "neko-documents-test-" ~ (() @trusted => randomUUID().toString)());
  scope (exit)
    (() @trusted => rmdirRecurse(dir))();
  auto s = new JsonFileSnapshotStorage(dir);
  string content;
  assert(!s.load("x", content));
  s.store("x", "[1]");
  assert(s.load("x", content) && content == "[1]");
}
