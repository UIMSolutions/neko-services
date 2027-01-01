/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Backups as JSON: the stored records of every tenant and a checksum that
/// detects damage (it does not prove who made the backup).
///
///   {"format": "uim-translation-backup", "version": 1, "scope": "tenant" | "service",
///    "createdAt", "createdBy", "checksum", "tenants": {"<tenant>": {"projects": [record, …], …}}}
module uim.platform.translation.persistence.mappers.backup;

import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.persistence;
import uim.platform.translation.ports;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

enum string backupFormatName = "uim-translation-backup";
enum long backupFormatVersion = 1;

/// The same text for the same content: members sorted by name.
string canonicalJson(Json j) @trusted {
  if (j.type == Json.Type.object) {
    auto members = j.get!(Json[string]);
    return "{" ~ members.keys.sort.map!(k => Json(k).toString ~ ":" ~ canonicalJson(members[k])).join(",") ~ "}";
  }
  if (j.type == Json.Type.array)
    return "[" ~ j.get!(Json[]).map!(e => canonicalJson(e)).join(",") ~ "]";
  return j.toString;
}

private string checksumOf(Json tenants) @trusted {
  import std.digest : LetterCase, toHexString;
  import std.digest.sha : sha256Of;

  return toHexString!(LetterCase.lower)(sha256Of(canonicalJson(tenants))).idup;
}

class JsonBackupFormat : IBackupFormat {
  string encode(const BackupSet b) @trusted {
    auto tenants = Json.emptyObject;
    foreach (t; b.tenants) {
      auto lists = Json.emptyObject;
      static foreach (name; TenantData.listNames) {
        {
          auto records = Json.emptyArray;
          foreach (e; __traits(getMember, t, name))
            records ~= entityToRecord(e);
          lists[name] = records;
        }
      }
      tenants[t.tenantId.value] = lists;
    }
    return Json([
      "format": Json(backupFormatName), "version": Json(backupFormatVersion),
      "scope": Json(b.wholeService ? "service" : "tenant"), "createdAt": Json(isoTimeText(b.createdAt)),
      "createdBy": Json(b.createdBy), "checksum": Json(checksumOf(tenants)), "tenants": tenants
    ]).toString;
  }

  BackupSet decode(string text) @trusted {
    Json j;
    try
      j = parseJsonString(text);
    catch (Exception)
      throw TranslationException.invalid("error.backupFormat");
    if (!j.isObject || textField(j, "format") != backupFormatName || "tenants" !in j || !j["tenants"].isObject)
      throw TranslationException.invalid("error.backupFormat");
    if (longField(j, "version") != backupFormatVersion)
      throw TranslationException.invalid("error.backupVersion", longField(j, "version").to!string);
    if (checksumOf(j["tenants"]) != textField(j, "checksum"))
      throw TranslationException.invalid("error.backupDamaged");
    BackupSet b;
    b.wholeService = textField(j, "scope") == "service";
    b.createdAt = parseIsoTime(textField(j, "createdAt"));
    b.createdBy = textField(j, "createdBy");
    auto members = j["tenants"].get!(Json[string]);
    foreach (tenant; members.keys.sort) {
      TenantData t;
      t.tenantId = TenantId(tenant);
      static foreach (name; TenantData.listNames) {
        {
          alias E = typeof(__traits(getMember, t, name)[0]);
          auto lists = members[tenant];
          if (["settings", "files", "mltrs", "mltrFiles"].canFind(name) && lists.isObject && name !in lists) // backups of former versions
            lists[name] = Json.emptyArray;
          if (!lists.isObject || name !in lists || lists[name].type != Json.Type.array)
            throw TranslationException.invalid("error.backupFormat");
          foreach (record; lists[name].get!(Json[])) {
            if (!record.isObject)
              throw TranslationException.invalid("error.backupFormat");
            __traits(getMember, t, name) ~= recordToEntity!(E, typeof(E.id))(record);
          }
        }
      }
      b.tenants ~= t;
    }
    return b;
  }
}

///
unittest {
  BackupSet b;
  b.createdAt = parseIsoTime("2026-01-02T03:04:05Z");
  TenantData t;
  t.tenantId = TenantId("acme");
  ProjectText d;
  d.id = ProjectTextId("d1");
  d.tenantId = t.tenantId;
  d.sourceText = "shop.example.com";
  d.translations = [TextTranslation("de", "Laden", TranslationProvider.llm, 88, 1, true, 42)];
  d.createdAt = 639_000_000_000_000_001;
  t.texts = [d];
  b.tenants = [t];
  auto format = new JsonBackupFormat;
  auto text = format.encode(b);
  assert(format.decode(text) == b);
  foreach (bad; ["", "[]", "{}", text[0 .. $ / 2], text.replace("shop.", "shop2."), text.replace(`"version":1`, `"version":2`)])
    assert(failsWith(TranslationErrorKind.invalid, () { format.decode(bad); }), bad);
}
