/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Repository persisted as one JSON file per collection (`storage=file`).
/// Writes go to a temporary file that replaces the old one atomically.
module uim.platform.portal.persistence.repositories.json_file;

import std.file : exists, mkdirRecurse, readText, rename, write;
import std.path : buildPath, dirName;
import vibe.data.json : Json, parseJsonString, serializeToJson, deserializeJson;
import uim.platform.portal.ports.repositories;
import uim.platform.portal.persistence.mappers;
import uim.platform.portal.persistence.records;
import uim.platform.portal.persistence.repositories.memory;

@safe:

class JsonFileRepository(T, TId) : MemoryRepository!(T, TId) {
  private string path;
  private string kind;

  this(string dataDir, string kind) {
    this.kind = kind;
    this.path = buildPath(dataDir, kind ~ ".json");
    load();
  }

  override void save(T entity) {
    super.save(entity);
    flush();
  }

  override bool remove(TId id) {
    auto removed = super.remove(id);
    if (removed)
      flush();
    return removed;
  }

  private void load() @trusted {
    if (!path.exists)
      return;
    auto doc = deserializeJson!CollectionDocument(parseJsonString(readText(path), path));
    foreach (r; doc.records) {
      auto e = fromRecord!T(r);
      items[e.id.value] = e;
    }
  }

  private void flush() @trusted {
    CollectionDocument doc;
    doc.kind = kind;
    foreach (e; items.byValue)
      doc.records ~= toRecord(e);
    mkdirRecurse(path.dirName);
    auto tmp = path ~ ".tmp";
    write(tmp, serializeToJson(doc).toPrettyString);
    rename(tmp, path);
  }
}

///
unittest {
  import std.file : rmdirRecurse, tempDir;
  import uim.platform.portal.domain;

  auto dir = buildPath(tempDir, "portal-repo-test-" ~ newId());
  scope (exit)
    () @trusted { rmdirRecurse(dir); }();
  auto repo = new JsonFileRepository!(Site, SiteId)(dir, "sites");
  repo.save(Site(SiteId("a"), "A", "a-site"));
  repo.save(Site(SiteId("b"), "B", "b-site"));
  assert(repo.remove(SiteId("b")));
  auto again = new JsonFileRepository!(Site, SiteId)(dir, "sites");
  Site s;
  assert(again.count == 1 && again.tryGet(SiteId("a"), s) && s.slug == "a-site");
}
