/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Files sent by clients as multipart/form-data.
module uim.platform.translation.presentation.http.uploads;

import vibe.http.server : HTTPServerRequest;
import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

struct Upload {
  string name;
  string contentType;
  immutable(ubyte)[] data;
}

/// vibe.d parses a form at the first access and throws if it is malformed or
/// a file name contains a path.
bool isReadableForm(HTTPServerRequest req) @trusted {
  try {
    cast(void) req.files.length;
    return true;
  } catch (Exception)
    return false;
}

/// The uploaded "file"; throws invalid without one.
Upload uploadedFile(HTTPServerRequest req) @trusted {
  import std.file : read;

  auto part = isReadableForm(req) ? "file" in req.files : null;
  if (part is null || part.filename.name.length == 0) {
    if (isReadableForm(req) && "file" in req.form) // a part without a file name
      return Upload("", "text/plain", req.form["file"].idup.representation);
    throw TranslationException.invalid("error.fileMissing");
  }
  return Upload(part.filename.name, part.headers.get("Content-Type", ""), (cast(ubyte[]) read(part.tempPath.toString)).idup);
}

/// The text of the uploaded "file".
string uploadedText(HTTPServerRequest req, out string fileName) @trusted {
  import std.utf : validate;

  auto f = uploadedFile(req);
  if (f.name.length == 0)
    throw TranslationException.invalid("error.fileMissing");
  fileName = f.name;
  auto text = cast(string) f.data;
  try
    validate(text);
  catch (Exception)
    throw TranslationException.invalid("error.importFormat");
  return text;
}

/// Paths of the APIs that take files. The body of other requests has to be smaller.
bool isUploadPath(string path, string restRoot) pure {
  return path.startsWith(documentApiRoot ~ "/translation") || (path.startsWith(softwareApiRoot ~ "/fileProjects/") && path.endsWith("/files"))
    || (path.endsWith("/files") && (path.startsWith(restRoot ~ "/company-mltrs/") || path.startsWith("/ui/")));
}

///
unittest {
  assert(isUploadPath("/translationhub/api/v2/fileProjects/1/files", "/api") && isUploadPath("/api/company-mltrs/1/files", "/api"));
  assert(!isUploadPath("/translationhub/api/v2/translate", "/api") && !isUploadPath("/api/projects", "/api"));
}
