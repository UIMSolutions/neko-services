/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driven port: low-level storage of file contents by key.
module uim.platform.portal.ports.storages.blob;

@safe:

interface IBlobStorage {
  void put(string key, const(ubyte)[] data);
  /// Throws if the key does not exist.
  ubyte[] get(string key);
  bool exists(string key);
  bool remove(string key);
  /// Bytes in use (best effort).
  ulong usedBytes();
}
