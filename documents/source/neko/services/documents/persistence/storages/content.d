/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Content stores for version binaries: volatile (memory) and file system.
module neko.services.documents.persistence.storages.content;

import std.digest : LetterCase, toHexString;
import std.digest.sha : sha256Of;
import std.file : exists, mkdirRecurse, read, rename, write;
static import std.file;
import std.path : buildPath, dirName;
import std.array : split;
import neko.services.documents.ports.storages;

@safe:

ContentInfo describe(const(ubyte)[] data) @trusted {
  return ContentInfo(cast(long) data.length, toHexString!(LetterCase.lower)(sha256Of(data)).idup);
}

/// Volatile content store (tests, "memory" mode).
class MemoryContentStore : IContentStore {
  private immutable(ubyte)[][string] blobs;

  ContentInfo put(string key, const(ubyte)[] data) {
    blobs[key] = data.idup;
    return describe(data);
  }

  bool get(string key, out immutable(ubyte)[] data) {
    if (auto p = key in blobs) {
      data = *p;
      return true;
    }
    return false;
  }

  void remove(string key) {
    blobs.remove(key);
  }

  string location() const {
    return "memory";
  }
}

/// One file per version below `directory` (`<tenant>/<document>/<version>.bin`).
/// Writes are atomic (temporary file + rename).
class FileContentStore : IContentStore {
  private string directory;

  this(string directory) @trusted {
    this.directory = directory;
    if (!directory.exists)
      mkdirRecurse(directory);
  }

  ContentInfo put(string key, const(ubyte)[] data) @trusted {
    auto file = path(key);
    auto dir = file.dirName;
    if (!dir.exists)
      mkdirRecurse(dir);
    auto tmp = file ~ ".tmp";
    write(tmp, data);
    rename(tmp, file);
    return describe(data);
  }

  bool get(string key, out immutable(ubyte)[] data) @trusted {
    auto file = path(key);
    if (!file.exists)
      return false;
    data = cast(immutable(ubyte)[]) read(file);
    return true;
  }

  void remove(string key) @trusted {
    auto file = path(key);
    if (file.exists)
      std.file.remove(file);
  }

  string location() const {
    return directory;
  }

  /// Keys are application generated, but every segment is sanitized anyway
  /// so that no key can escape `directory`.
  private string path(string key) const {
    string[] parts = [directory];
    foreach (segment; key.split("/"))
      parts ~= safeSegment(segment);
    parts[$ - 1] ~= ".bin";
    return buildPath(parts);
  }
}

/// Only [A-Za-z0-9_-]; everything else (incl. '.') becomes '_'.
string safeSegment(string segment) pure {
  char[] s;
  foreach (char c; segment)
    s ~= ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_') ? c : '_';
  return s.length > 0 ? s.idup : "_";
}

///
unittest {
  import std.file : tempDir, rmdirRecurse;
  import std.uuid : randomUUID;

  assert(safeSegment("../etc") == "___etc" && safeSegment("") == "_");
  auto mem = new MemoryContentStore;
  auto info = mem.put("t/d/v", cast(const(ubyte)[]) "hello");
  assert(info.size == 5 && info.checksum == "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824");
  immutable(ubyte)[] back;
  assert(mem.get("t/d/v", back) && back == cast(immutable(ubyte)[]) "hello");

  auto dir = buildPath(tempDir, "neko-documents-test-" ~ (() @trusted => randomUUID().toString)());
  scope (exit)
    (() @trusted => rmdirRecurse(dir))();
  auto fs = new FileContentStore(dir);
  fs.put("tenant/../doc/ver", cast(const(ubyte)[]) [1, 2, 3]);
  assert(fs.get("tenant/../doc/ver", back) && back == [1, 2, 3]);
  fs.remove("tenant/../doc/ver");
  assert(!fs.get("tenant/../doc/ver", back));
}
