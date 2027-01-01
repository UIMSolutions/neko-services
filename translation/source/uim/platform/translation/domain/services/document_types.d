/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Media types and file names of documents and software files.
module uim.platform.translation.domain.services.document_types;

import std.path : baseName, extension;
import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// How a document is taken apart.
enum DocumentFormat {
  text, /// line by line
  html,
  xliff,
  json,
  properties,
  office /// Word, PowerPoint, Excel: a ZIP archive of XML files
}

private struct DocumentType {
  string extension;
  string mediaType;
  DocumentFormat format;
}

private enum string openXml = "application/vnd.openxmlformats-officedocument.";

private immutable DocumentType[] documentTypes = [
  DocumentType(".txt", "text/plain", DocumentFormat.text), DocumentType(".md", "text/markdown", DocumentFormat.text),
  DocumentType(".html", "text/html", DocumentFormat.html), DocumentType(".htm", "text/html", DocumentFormat.html),
  DocumentType(".xlf", "application/x-xliff+xml", DocumentFormat.xliff), DocumentType(".xliff", "application/x-xliff+xml", DocumentFormat.xliff),
  DocumentType(".json", "application/json", DocumentFormat.json),
  DocumentType(".properties", "text/x-java-properties", DocumentFormat.properties),
  DocumentType(".docx", openXml ~ "wordprocessingml.document", DocumentFormat.office),
  DocumentType(".docm", "application/vnd.ms-word.document.macroenabled.12", DocumentFormat.office),
  DocumentType(".dotx", openXml ~ "wordprocessingml.template", DocumentFormat.office),
  DocumentType(".dotm", "application/vnd.ms-word.template.macroenabled.12", DocumentFormat.office),
  DocumentType(".pptx", openXml ~ "presentationml.presentation", DocumentFormat.office),
  DocumentType(".pptm", "application/vnd.ms-powerpoint.presentation.macroenabled.12", DocumentFormat.office),
  DocumentType(".ppsx", openXml ~ "presentationml.slideshow", DocumentFormat.office),
  DocumentType(".ppsm", "application/vnd.ms-powerpoint.slideshow.macroenabled.12", DocumentFormat.office),
  DocumentType(".potx", openXml ~ "presentationml.template", DocumentFormat.office),
  DocumentType(".potm", "application/vnd.ms-powerpoint.template.macroenabled.12", DocumentFormat.office),
  DocumentType(".xlsx", openXml ~ "spreadsheetml.sheet", DocumentFormat.office),
  DocumentType(".xlsm", "application/vnd.ms-excel.sheet.macroenabled.12", DocumentFormat.office),
  DocumentType(".xltx", openXml ~ "spreadsheetml.template", DocumentFormat.office),
  DocumentType(".xltm", "application/vnd.ms-excel.template.macroenabled.12", DocumentFormat.office),
];

/// "Text/HTML; charset=utf-8" → "text/html"
string plainMediaType(string contentType) {
  auto semicolon = contentType.indexOf(';');
  return (semicolon < 0 ? contentType : contentType[0 .. semicolon]).strip.toLower;
}

/// Throws invalid for a type that cannot be translated ("" = plain text).
DocumentFormat documentFormatOf(string contentType) {
  auto type = plainMediaType(contentType);
  auto found = documentTypes.find!(d => d.mediaType == type);
  if (found.length)
    return found[0].format;
  if (type.canFind("json"))
    return DocumentFormat.json;
  if (type.canFind("properties"))
    return DocumentFormat.properties;
  if (type.canFind("xliff"))
    return DocumentFormat.xliff;
  if (type.length == 0 || type.startsWith("text/"))
    return DocumentFormat.text;
  throw TranslationException.invalid("error.documentType", contentType);
}

/// The media type of a file name, "" if it is unknown.
string mediaTypeOfFile(string name) {
  auto wanted = name.extension.toLower;
  auto found = documentTypes.find!(d => d.extension == wanted);
  return found.length ? found[0].mediaType : "";
}

/// ".docx" for the type of Word documents, "" if it is unknown.
string extensionOfType(string contentType) {
  auto type = plainMediaType(contentType);
  auto found = documentTypes.find!(d => d.mediaType == type);
  return found.length ? found[0].extension : "";
}

/// The type of a software file by its name; throws invalid for others.
FileType fileTypeOfName(string name) {
  switch (name.extension.toLower) {
  case ".properties":
    return FileType.properties;
  case ".json":
    return FileType.json;
  case ".xlf", ".xliff":
    return FileType.xliff;
  case ".xml":
    return FileType.androidXml;
  case ".strings":
    return FileType.iosStrings;
  default:
    throw TranslationException.invalid("error.fileFormat", name.baseName);
  }
}

/// A relative path that stays in its folder: the files of an archive get such names.
bool isSafeFilePath(string path) {
  return path.length > 0 && path.length <= 500 && path[0] != '/' && !path.any!(c => c < ' ' || c == '\\' || c == ':')
    && path.split("/").all!(part => part.length > 0 && part != "." && part != "..");
}

///
unittest {
  assert(documentFormatOf("text/html; charset=UTF-8") == DocumentFormat.html && documentFormatOf("") == DocumentFormat.text);
  assert(documentFormatOf(mediaTypeOfFile("A.DOCX")) == DocumentFormat.office && documentFormatOf("text/csv") == DocumentFormat.text);
  assert(extensionOfType("text/html") == ".html" && mediaTypeOfFile("x.pdf") == "");
  assert(failsWith(TranslationErrorKind.invalid, () { documentFormatOf("application/pdf"); }));
  assert(fileTypeOfName("i18n/i18n.properties") == FileType.properties && fileTypeOfName("a.XLF") == FileType.xliff);
  assert(failsWith(TranslationErrorKind.invalid, () { fileTypeOfName("a.exe"); }));
  assert(isSafeFilePath("src/i18n/i18n.properties"));
  foreach (bad; ["", "/etc/passwd", "../x", "a/../b", "a//b", `a\b`, "C:x", "a\nb"])
    assert(!isSafeFilePath(bad), bad);
}
