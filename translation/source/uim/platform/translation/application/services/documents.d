/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Documents of every supported format: opened, translated text by text, and written in the same format.
/// Office files are ZIP archives of XML files; parts without texts are copied as they are.
module uim.platform.translation.application.services.documents;

import std.base64 : Base64, Base64Exception;
import std.zip : ArchiveMember, CompressionMethod, ZipArchive;
import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

/// Most bytes of the XML files in an office document: small archives can hold huge files.
enum size_t maxOfficeBytes = 100 * 1024 * 1024;

struct OpenDocument {
  DocumentFormat format;
  bool binary; /// the content came as base64
  long characters;
  private SegmentedText[] parts;
  private string[] names; /// of the parts in the archive
  private ZipArchive archive;

  /// The start of the texts, to recognize their language.
  string sample() const {
    auto o = appender!string;
    foreach (p; parts)
      foreach (s; p.segments) {
        o ~= s.text;
        o ~= "\n";
        if (o[].length > 8000)
          return o[];
      }
    return o[];
  }

  /// The translated document, as base64 if it was opened like that.
  string translate(scope string delegate(string) @safe one) {
    string render(ref SegmentedText part) {
      return part.render((const TextSegment s) => one(s.text));
    }

    if (archive is null) {
      auto text = render(parts[0]);
      return binary ? Base64.encode(text.representation).idup : text;
    }
    foreach (i, name; names)
      replaceMember(archive, name, render(parts[i]));
    return encodedArchive(archive);
  }
}

private TranslationException unreadable(string what) {
  return TranslationException.invalid("error.fileFormat", what);
}

immutable(ubyte)[] bytesOfBase64(string text) @trusted {
  try
    return Base64.decode(text.filter!(c => c != '\n' && c != '\r').map!(c => cast(char) c).array).idup;
  catch (Exception)
    throw unreadable("base64");
}

/// Text of a file; throws invalid if it is not UTF-8.
string textOfBytes(immutable(ubyte)[] data, string name) @trusted {
  import std.utf : validate;

  auto text = cast(string) data;
  try
    validate(text);
  catch (Exception)
    throw unreadable(name);
  return text.startsWith("\uFEFF") ? text["\uFEFF".length .. $] : text;
}

/// XLIFF files name their languages themselves: they count where the request names none.
void completeLanguages(string content, string contentType, string encoding, ref string source, ref string target) {
  if ((source.length && target.length) || documentFormatOf(contentType) != DocumentFormat.xliff)
    return;
  foreach (token; tokenizeMarkup(encoding == "base64" ? textOfBytes(bytesOfBase64(content), contentType) : content, false))
    if (token.opens("file")) {
      if (source.length == 0)
        source = normalizeLanguage(token.attribute("source-language"));
      if (target.length == 0)
        target = normalizeLanguage(token.attribute("target-language"));
      return;
    }
}

/// content: a text, or base64 with the encoding "base64". Throws invalid for broken and for too long documents.
OpenDocument openDocument(string content, string contentType, string encoding, string targetLanguage, size_t maxLength) {
  OpenDocument d;
  d.format = documentFormatOf(contentType);
  d.binary = encoding == "base64";
  if (d.format == DocumentFormat.office) {
    if (!d.binary)
      throw unreadable(contentType);
    openOffice(d, bytesOfBase64(content));
    d.characters = d.parts.map!(p => p.segments.map!(s => s.text.walkLength).sum).sum;
    requireLength(d.characters, maxLength);
    return d;
  }
  auto text = d.binary ? textOfBytes(bytesOfBase64(content), contentType) : content;
  d.characters = text.walkLength;
  requireLength(d.characters, maxLength);
  final switch (d.format) {
  case DocumentFormat.text:
    d.parts = [segmentLines(text)];
    break;
  case DocumentFormat.html:
    d.parts = [segmentHtml(text)];
    break;
  case DocumentFormat.xliff:
    d.parts = [segmentXliff(text, targetLanguage)];
    break;
  case DocumentFormat.json:
    d.parts = [segmentJson(text)];
    break;
  case DocumentFormat.properties:
    d.parts = [segmentProperties(text)];
    break;
  case DocumentFormat.office:
    assert(false);
  }
  return d;
}

private void requireLength(long characters, size_t maxLength) {
  if (characters > maxLength)
    throw TranslationException.invalid("error.tooLong", "@field.content", maxLength.to!string);
}

private SegmentedText segmentLines(string text) {
  SegmentedText result;
  string before;
  foreach (i, line; text.split("\n")) {
    if (i)
      before ~= "\n";
    if (line.strip.length == 0) {
      before ~= line;
      continue;
    }
    result.segments ~= TextSegment(before, "", line);
    before = "";
  }
  result.tail = before;
  return result;
}

// ── office ──────────────────────────────────────────────────────────────────

/// Does a file of the archive hold texts that people read?
private bool hasTexts(string name) {
  if (!name.endsWith(".xml"))
    return false;
  auto word = name.startsWith("word/") && ["document", "header", "footer", "footnotes", "endnotes", "comments"].any!(n => name["word/".length
      .. $].startsWith(n)) && !name["word/".length .. $].canFind('/');
  return word || name.startsWith("ppt/slides/slide") || name.startsWith("ppt/notesSlides/notesSlide") || name == "xl/sharedStrings.xml"
    || name.startsWith("xl/worksheets/sheet");
}

private void openOffice(ref OpenDocument d, immutable(ubyte)[] data) @trusted {
  try {
    d.archive = new ZipArchive(data.dup);
  } catch (Exception)
    throw unreadable("ZIP");
  if ("[Content_Types].xml" !in d.archive.directory)
    throw unreadable("ZIP");
  size_t room = maxOfficeBytes;
  foreach (name; d.archive.directory.keys.sort.filter!(n => hasTexts(n))) {
    auto xml = textOfBytes(expanded(d.archive.directory[name], room), name);
    room -= xml.length;
    auto part = segmentOfficeXml(xml);
    if (part.segments.length == 0)
      continue;
    d.names ~= name;
    d.parts ~= part;
  }
}

/// Like ZipArchive.expand, but never more than room bytes, whatever the archive claims.
private immutable(ubyte)[] expanded(ArchiveMember m, size_t room) @trusted {
  import etc.c.zlib;

  auto packed = m.compressedData;
  if (m.compressionMethod == CompressionMethod.none) {
    if (packed.length > room)
      throw unreadable(m.name);
    return packed.idup;
  }
  if (m.compressionMethod != CompressionMethod.deflate || m.expandedSize > room)
    throw unreadable(m.name);
  auto data = new ubyte[m.expandedSize];
  z_stream z;
  z.next_in = packed.ptr;
  z.avail_in = cast(uint) packed.length;
  z.next_out = data.ptr;
  z.avail_out = cast(uint) data.length;
  if (inflateInit2(&z, -15) != Z_OK)
    throw unreadable(m.name);
  scope (exit)
    inflateEnd(&z);
  if (data.length && (inflate(&z, Z_FINISH) != Z_STREAM_END || z.total_out != data.length))
    throw unreadable(m.name);
  return cast(immutable) data;
}

private ArchiveMember memberOf(string name, const(ubyte)[] content) @trusted {
  auto m = new ArchiveMember;
  m.name = name;
  m.compressionMethod = CompressionMethod.deflate;
  m.expandedData = content.dup;
  return m;
}

private void replaceMember(ZipArchive archive, string name, string content) @trusted {
  archive.deleteMember(archive.directory[name]);
  archive.addMember(memberOf(name, content.representation));
}

/// Flag of a member whose sizes are written after its data, as office programs do. Phobos copies the flag but writes
/// the sizes in front; programs would look for what is not there and call the file damaged.
private enum ushort sizesFollow = 8;

private string encodedArchive(ZipArchive archive) @trusted {
  foreach (m; archive.directory)
    m.flags &= ~sizesFollow;
  return Base64.encode(cast(ubyte[]) archive.build()).idup;
}

/// A file of an archive.
struct NamedContent {
  string name;
  string content;
}

immutable(ubyte)[] zipOf(const NamedContent[] files) @trusted {
  auto archive = new ZipArchive;
  foreach (f; files)
    archive.addMember(memberOf(f.name, f.content.representation));
  return (cast(ubyte[]) archive.build()).idup;
}

///
unittest {
  string up(string s) @safe {
    return s.toUpper;
  }

  string translated(string content, string type) @safe {
    return openDocument(content, type, "", "", 1000).translate(&up);
  }

  assert(translated("a\n\n b\n", "text/plain") == "A\n\n B\n" && translated("", "") == "");
  assert(translated("<p>a <i>b</i></p>", "text/html; charset=utf-8") == "<p>A <i>B</i></p>");
  assert(translated(`{"b": "x \"y\" \\", "a" : ["é/", 1.50, 12345678901234567890123, null, true], "": ""}`, "application/json")
      == `{"b": "X \"Y\" \\", "a" : ["É/", 1.50, 12345678901234567890123, null, true], "": ""}`);
  foreach (wrong; ["", "{", `{"a": x}`, `["a"] b`, `"open`, `"a\`, "[1e999]"])
    assert(failsWith(TranslationErrorKind.invalid, () { translated(wrong, "application/json"); }), wrong);
  assert(failsWith(TranslationErrorKind.invalid, () { openDocument("abc", "", "", "", 2); }));
  assert(openDocument("YQ==", "text/plain", "base64", "", 10).translate(&up) == "QQ==");

  auto word = (() @trusted => Base64.encode(zipOf([
        NamedContent("[Content_Types].xml", "<Types/>"), NamedContent("word/document.xml", "<w:p><w:t>save</w:t></w:p>"),
        NamedContent("word/styles.xml", "<w:t>keep</w:t>")
      ])).idup)();
  word = (() @trusted {
    auto archive = new ZipArchive(Base64.decode(word));
    foreach (m; archive.directory)
      m.flags |= sizesFollow;
    return Base64.encode(cast(ubyte[]) archive.build()).idup;
  })();
  auto type = mediaTypeOfFile("a.docx");
  auto d = openDocument(word, type, "base64", "", 100);
  assert(d.characters == 4 && d.sample == "save\n");
  auto back = (() @trusted => new ZipArchive(bytesOfBase64(d.translate(&up)).dup))();
  assert((() @trusted => back.directory.byValue.all!(m => (m.flags & sizesFollow) == 0))());
  string member(string name) @trusted {
    return cast(string) back.expand(back.directory[name]).idup;
  }

  assert(member("word/document.xml") == "<w:p><w:t>SAVE</w:t></w:p>" && member("word/styles.xml") == "<w:t>keep</w:t>");
  foreach (bad; ["", "AAAA", "*"])
    assert(failsWith(TranslationErrorKind.invalid, () { openDocument(bad, type, "base64", "", 100); }), bad);
  assert(failsWith(TranslationErrorKind.invalid, () { openDocument(word, type, "base64", "", 3); }));
}
