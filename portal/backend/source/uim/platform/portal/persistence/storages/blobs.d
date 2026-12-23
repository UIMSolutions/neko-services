/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Blob storages for file contents: in memory and on the local file system.
module uim.platform.portal.persistence.storages.blobs;

import std.algorithm : all, canFind;
import std.ascii : isHexDigit;
import std.file : dirEntries, mkdirRecurse, read, rename, write, SpanMode, DirEntry;
static import std.file;
import std.path : buildPath, dirName;
import uim.platform.portal.ports.storages;

@safe:

/// Keys are ids: hex digits and "-" only, so they can never escape the storage directory.
bool isValidBlobKey(string key) pure {
  return key.length >= 8 && key.length <= 64 && key.all!(c => c.isHexDigit || c == '-');
}

private void checkKey(string key) pure {
  if (!isValidBlobKey(key))
    throw new Exception("invalid blob key");
}

class MemoryBlobStorage : IBlobStorage {
  private ubyte[][string] blobs;

  void put(string key, const(ubyte)[] data) {
    checkKey(key);
    blobs[key] = data.dup;
  }

  ubyte[] get(string key) {
    checkKey(key);
    if (auto p = key in blobs)
      return (*p).dup;
    throw new Exception("blob not found");
  }

  bool exists(string key) {
    return isValidBlobKey(key) && (key in blobs) !is null;
  }

  bool remove(string key) {
    return isValidBlobKey(key) && blobs.remove(key);
  }

  ulong usedBytes() {
    ulong n;
    foreach (b; blobs.byValue)
      n += b.length;
    return n;
  }
}

/// Stores each blob as `<root>/<first two key chars>/<key>`.
class FileSystemBlobStorage : IBlobStorage {
  private string root;

  this(string root) @trusted {
    this.root = root;
    mkdirRecurse(root);
  }

  private string pathOf(string key) const {
    checkKey(key);
    return buildPath(root, key[0 .. 2], key);
  }

  void put(string key, const(ubyte)[] data) @trusted {
    auto p = pathOf(key);
    mkdirRecurse(p.dirName);
    auto tmp = p ~ ".tmp";
    write(tmp, data);
    rename(tmp, p);
  }

  ubyte[] get(string key) @trusted {
    return cast(ubyte[]) read(pathOf(key));
  }

  bool exists(string key) @trusted {
    return isValidBlobKey(key) && std.file.exists(pathOf(key));
  }

  bool remove(string key) @trusted {
    if (!exists(key))
      return false;
    std.file.remove(pathOf(key));
    return true;
  }

  ulong usedBytes() @trusted {
    ulong n;
    foreach (DirEntry e; dirEntries(root, SpanMode.depth))
      if (e.isFile)
        n += e.size;
    return n;
  }
}

///
unittest {
  import std.file : rmdirRecurse, tempDir;

  assert(isValidBlobKey("0f3a9c1e-aaaa") && !isValidBlobKey("../../etc") && !isValidBlobKey("x"));
  auto dir = buildPath(tempDir, "portal-blob-test");
  scope (exit)
    () @trusted { if (std.file.exists(dir)) rmdirRecurse(dir); }();
  foreach (IBlobStorage s; [cast(IBlobStorage) new MemoryBlobStorage, new FileSystemBlobStorage(dir)]) {
    s.put("abcdef12", [1, 2, 3]);
    assert(s.exists("abcdef12") && s.get("abcdef12") == [1, 2, 3] && s.usedBytes == 3);
    assert(s.remove("abcdef12") && !s.exists("abcdef12"));
  }
}
