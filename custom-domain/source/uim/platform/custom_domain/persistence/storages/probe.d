/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Asks the storage for a record that does not exist.
module uim.platform.custom_domain.persistence.storages.probe;

import uim.platform.custom_domain.persistence;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

class DocumentStoreProbe : IStorageProbe {
  protected IDocumentStore store;
  protected string name;
  protected string file;

  /// file: of the storages file and sqlite; its directory must be writable.
  this(IDocumentStore store, string kind, string file = "") {
    this.store = store;
    this.name = kind;
    this.file = file;
  }

  string kind() const {
    return name;
  }

  void ping() @trusted {
    import core.sys.posix.unistd : access, W_OK;
    import std.path : dirName;

    store.get(Collections.roles, "-", "-");
    if (file.length)
      enforce(access(dirName(file).toStringz, W_OK) == 0, "the directory of '" ~ file ~ "' is not writable");
  }
}

///
unittest {
  new DocumentStoreProbe(new MemoryDocumentStore, "memory").ping();
  import std.exception : assertThrown;

  assertThrown(new DocumentStoreProbe(new MemoryDocumentStore, "file", "/nonexistent/x.json").ping());
}
