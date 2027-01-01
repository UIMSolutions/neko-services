/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Exports and backups as files, for the web console, REST and the command line.
module uim.platform.translation.presentation.http.downloads;

import vibe.http.server : HTTPServerResponse;
import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

/// A generated file.
struct DataFile {
  string name;
  string contentType;
  string content;
}

/// Always a download, never shown as a page of this origin.
void writeDownload(HTTPServerResponse res, DataFile f) @trusted {
  res.headers["Content-Disposition"] = `attachment; filename="` ~ f.name ~ `"`; // generated names are ASCII
  res.headers["X-Content-Type-Options"] = "nosniff";
  res.headers["Cache-Control"] = "no-store";
  res.writeBody(f.content.representation, f.contentType); // may be binary
}

string contentTypeOf(DataFormat f) {
  return f == DataFormat.csv ? "text/csv" : f == DataFormat.yaml ? "application/yaml" : "application/json";
}

DataFile exportFile(IExchangeData exchange, TenantId t, string resource, string format, const Caller caller) {
  auto f = parseDomainEnumOr(format, DataFormat.json, "format");
  auto text = exchange.exportData(t, resource, f, caller);
  return DataFile("translation-" ~ (resource.length ? resource : "export") ~ "-" ~ timeStamp ~ "." ~ cast(string) f,
    contentTypeOf(f) ~ "; charset=UTF-8", text);
}

DataFile backupFile(IManageBackups backups, TenantId t, bool wholeService, const Caller caller) {
  auto text = backups.create(t, wholeService, caller);
  return DataFile("translation-backup-" ~ (wholeService ? "all" : t.value) ~ "-" ~ timeStamp ~ ".json",
    "application/json; charset=UTF-8", text);
}

/// The translated files of a project. file null: of all files.
DataFile translationsZip(IManageProjectFiles files, const TranslationProject project, ProjectFileId file, const string[] languages,
  const Caller caller) @trusted {
  auto data = files.download(project.tenantId, project.id, file, languages, caller);
  return DataFile("translations-" ~ project.id.value ~ ".zip", "application/zip", cast(string) data);
}

private string timeStamp() {
  return isoTimeText(nowStdTime).filter!(c => c != '-' && c != ':').to!string;
}
