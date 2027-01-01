/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Files of software and documents taken apart into their texts and everything around them.
/// Putting the translated texts in place gives the translated file, with the rest as it was.
module uim.platform.translation.application.services.file_formats;

import std.ascii : isWhite;
import std.functional : toDelegate;
import std.json : JSONOptions, JSONValue;
import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

/// How a text is written into its file.
enum TextEncoding {
  plain,
  markup,
  android,
  json,
  strings,
  properties,
  asciiProperties /// other characters as \uXXXX
}

struct TextSegment {
  string before; /// what stands between the former text and this one
  string key; /// unique in the file, if the format has keys
  string text; /// decoded
  string textType; /// SAP code, "" if the file names none
  long maxLength;
  string note;
}

struct SegmentedText {
  TextSegment[] segments;
  string tail;
  TextEncoding encoding;

  string render(scope string delegate(const TextSegment) @safe translated) const {
    auto o = appender!string;
    foreach (s; segments) {
      o ~= s.before;
      o ~= encodeText(translated(s), encoding);
    }
    o ~= tail;
    return o[];
  }

  /// The segments with keys that a project accepts: no spaces, not too long, no duplicates.
  void completeKeys() {
    bool[string] used;
    foreach (ref s; segments) {
      auto key = safeKey(s.key);
      auto unique = key;
      for (size_t n = 2; unique in used; n++)
        unique = key ~ "#" ~ n.to!string;
      used[unique] = true;
      s.key = unique;
    }
  }
}

/// Collects what belongs to the next text.
private struct Collector {
  SegmentedText result;
  private Appender!string literal;

  void skip(string raw) {
    literal ~= raw;
  }

  void add(TextSegment s) {
    s.before = literal[];
    literal = appender!string;
    result.segments ~= s;
  }

  SegmentedText finish(TextEncoding encoding) {
    result.tail = literal[];
    result.encoding = encoding;
    return result;
  }

  /// A text of markup. Spaces around it and unknown entities are not part of it.
  void addMarkup(string raw, TextSegment like, scope string delegate(string) @safe decode = null) {
    decodeMarkup(raw, (string text, bool unknownEntity) {
      if (unknownEntity)
        return skip(text);
      size_t from, to = text.length;
      while (from < to && isWhite(text[from]))
        from++;
      while (to > from && isWhite(text[to - 1]))
        to--;
      skip(encodeMarkup(text[0 .. from]));
      if (to > from) {
        like.text = decode is null ? text[from .. to] : decode(text[from .. to]);
        add(like);
      }
      skip(encodeMarkup(text[to .. $]));
    });
  }
}

private enum size_t longestKey = 180;

private string safeKey(string key) {
  auto k = key.strip;
  if (k.any!(c => isWhite(c) || c < ' ')) {
    auto o = appender!string;
    foreach (char c; k)
      if (isWhite(c) || c < ' ' || c == '%')
        o ~= "%%%02X".format(cast(uint) c);
      else
        o ~= c;
    k = o[];
  }
  if (k.length == 0)
    return "text";
  if (k.length > longestKey) {
    import std.digest : LetterCase, toHexString;
    import std.digest.sha : sha256Of;

    auto end = longestKey - 17;
    while (end > 0 && (k[end] & 0xC0) == 0x80) // not in the middle of a character
      end--;
    k = k[0 .. end] ~ "~" ~ toHexString!(LetterCase.lower)(sha256Of(k))[0 .. 16].idup;
  }
  return k;
}

string encodeText(string text, TextEncoding encoding) @trusted {
  final switch (encoding) {
  case TextEncoding.plain:
    return text;
  case TextEncoding.markup:
    return encodeMarkup(text);
  case TextEncoding.android:
    return encodeMarkup(text.replace(`\`, `\\`).replace("'", `\'`).replace(`"`, `\"`).replace("\n", `\n`));
  case TextEncoding.json:
    return JSONValue(text).toString(JSONOptions.doNotEscapeSlashes);
  case TextEncoding.strings:
    return text.replace(`\`, `\\`).replace(`"`, `\"`).replace("\n", `\n`);
  case TextEncoding.properties:
  case TextEncoding.asciiProperties:
    auto o = appender!string;
    foreach (i, dchar c; text) {
      if (c == '\\')
        o ~= `\\`;
      else if (c == '\n')
        o ~= `\n`;
      else if (c == '\r')
        o ~= `\r`;
      else if (c == '\t')
        o ~= `\t`;
      else if (c == ' ' && i == 0)
        o ~= `\ `;
      else if (c > 126 && encoding == TextEncoding.asciiProperties) {
        wchar[2] units;
        import std.utf : encode;

        foreach (u; units[0 .. encode(units, c)])
          o ~= "\\u%04X".format(cast(uint) u);
      } else
        o ~= c;
    }
    return o[];
  }
}

/// The texts of a software file; throws invalid if the file is not of the type.
SegmentedText segmentsOfFile(FileType type, string content, string targetLanguage = "", bool asciiOnly = false) {
  SegmentedText s;
  final switch (type) {
  case FileType.properties:
    s = segmentProperties(content);
    if (asciiOnly)
      s.encoding = TextEncoding.asciiProperties;
    break;
  case FileType.json:
    s = segmentJson(content);
    break;
  case FileType.xliff:
    s = segmentXliff(content, targetLanguage);
    break;
  case FileType.androidXml:
    s = segmentAndroid(content);
    break;
  case FileType.iosStrings:
    s = segmentStrings(content);
    break;
  }
  s.completeKeys();
  return s;
}

// ── .properties ─────────────────────────────────────────────────────────────

/// A comment like "#XBUT,20: Saves the order" describes the next text.
SegmentedText segmentProperties(string content) {
  Collector c;
  TextSegment next;
  size_t i;
  while (i < content.length) {
    auto start = i;
    while (i < content.length && (content[i] == ' ' || content[i] == '\t' || content[i] == '\f'))
      i++;
    if (i < content.length && (content[i] == '#' || content[i] == '!' || content[i] == '\n' || content[i] == '\r')) {
      auto end = content.indexOf('\n', i);
      auto stop = end < 0 ? content.length : end + 1;
      if (content[i] == '#')
        readAnnotation(content[i + 1 .. stop].strip, next);
      c.skip(content[start .. stop]);
      i = stop;
      continue;
    }
    // the key ends with a separator that has no backslash
    auto keyStart = i;
    while (i < content.length && !"=: \t\f\r\n".canFind(content[i]))
      i += content[i] == '\\' ? 2 : 1;
    i = min(i, content.length);
    auto key = unescapeProperties(content[keyStart .. i]);
    while (i < content.length && (content[i] == ' ' || content[i] == '\t' || content[i] == '\f'))
      i++;
    if (i < content.length && (content[i] == '=' || content[i] == ':')) {
      i++;
      while (i < content.length && (content[i] == ' ' || content[i] == '\t' || content[i] == '\f'))
        i++;
    }
    c.skip(content[start .. i]);
    // the value ends with the line, unless that ends with a backslash
    auto valueStart = i;
    while (i < content.length && content[i] != '\n') {
      if (content[i] == '\\' && i + 2 < content.length && content[i + 1] == '\r' && content[i + 2] == '\n')
        i++;
      i += content[i] == '\\' || (content[i] == '\r' && i > valueStart && content[i - 1] == '\\') ? 2 : 1;
    }
    i = min(i, content.length);
    auto end = i;
    if (end > valueStart && content[end - 1] == '\r')
      end--;
    auto value = unescapeProperties(content[valueStart .. end]);
    if (key.length && value.strip.length) {
      next.key = key;
      next.text = value;
      c.add(next);
    } else
      c.skip(content[valueStart .. end]);
    next = TextSegment.init;
    c.skip(content[end .. i]);
  }
  return c.finish(TextEncoding.properties);
}

/// "XBUT,20: note"
private void readAnnotation(string comment, ref TextSegment next) {
  auto colon = comment.indexOf(':');
  auto head = (colon < 0 ? comment : comment[0 .. colon]).strip;
  auto comma = head.indexOf(',');
  auto code = (comma < 0 ? head : head[0 .. comma]).strip;
  if (code.length != 4 || !isTextTypeCode(code) || (code[0] != 'X' && code[0] != 'Y'))
    return;
  next.textType = code;
  next.note = colon < 0 ? "" : comment[colon + 1 .. $].strip;
  next.maxLength = 0;
  if (comma >= 0)
    try
      next.maxLength = clamp(head[comma + 1 .. $].strip.to!long, 0, 1_000_000);
    catch (ConvException) { // not a length
    }
}

private string unescapeProperties(string raw) {
  if (!raw.canFind('\\'))
    return raw;
  import std.utf : decode, toUTF8;

  auto units = appender!wstring; // \uXXXX are UTF-16
  for (size_t i = 0; i < raw.length;) {
    if (raw[i] != '\\' || i + 1 >= raw.length) {
      units ~= decode(raw, i);
      continue;
    }
    auto c = raw[i + 1];
    i += 2;
    if (c == 'u' && i + 4 <= raw.length)
      try {
        units ~= cast(wchar) raw[i .. i + 4].to!ushort(16);
        i += 4;
        continue;
      } catch (ConvException)
        throw TranslationException.invalid("error.fileFormat", ".properties");
    if (c == '\r' || c == '\n') { // the value goes on in the next line
      if (c == '\r' && i < raw.length && raw[i] == '\n')
        i++;
      while (i < raw.length && (raw[i] == ' ' || raw[i] == '\t'))
        i++;
    } else if (c < 0x80)
      units ~= cast(wchar)(c == 'n' ? '\n' : c == 't' ? '\t' : c == 'r' ? '\r' : c == 'f' ? '\f' : c);
    else {
      i--;
      units ~= decode(raw, i);
    }
  }
  try {
    import std.utf : validate;

    validate(units[]);
    return toUTF8(units[]);
  } catch (Exception) // half of a surrogate pair
    throw TranslationException.invalid("error.fileFormat", ".properties");
}

// ── JSON ────────────────────────────────────────────────────────────────────

/// Keys are paths: {"a": {"b": ["x"]}} has the text a.b.0
SegmentedText segmentJson(string content) {
  struct Level {
    bool isObject;
    string key;
    size_t index;
  }

  requireJson(content);
  Collector c;
  Level[] levels;
  size_t i;
  while (i < content.length) {
    auto ch = content[i];
    if (ch != '"') {
      if (ch == '{' || ch == '[')
        levels ~= Level(ch == '{');
      else if (ch == '}' || ch == ']')
        levels = levels[0 .. $ - 1];
      else if (ch == ',' && levels.length)
        levels[$ - 1].index++;
      c.skip(content[i .. i + 1]);
      i++;
      continue;
    }
    auto start = i++;
    while (content[i] != '"')
      i += content[i] == '\\' ? 2 : 1;
    auto literal = content[start .. ++i];
    auto text = textOfJson(literal);
    if (levels.length && levels[$ - 1].isObject && content[i .. $].stripLeft.startsWith(":")) {
      levels[$ - 1].key = text;
      c.skip(literal);
    } else if (text.strip.length == 0)
      c.skip(literal);
    else {
      TextSegment s;
      s.key = levels.map!(l => l.isObject ? l.key : l.index.to!string).join(".");
      s.text = text;
      c.add(s);
    }
  }
  return c.finish(TextEncoding.json);
}

// ── markup ──────────────────────────────────────────────────────────────────

/// Is an element of HTML excluded from the translation?
private bool isExcluded(const MarkupToken t) {
  return t.attribute("translate").toLower == "no" || t.attribute("class").split(" ").canFind("notranslate");
}

/// The texts between the tags. translate="no" excludes an element.
SegmentedText segmentHtml(string content) {
  Collector c;
  string excluded; /// name of the excluded element
  size_t depth; /// of elements with this name in it
  foreach (t; tokenizeMarkup(content, true)) {
    if (depth) {
      if (t.name == excluded)
        depth += t.kind == MarkupKind.open ? 1 : t.kind == MarkupKind.close ? -1 : 0;
      c.skip(t.raw);
    } else if (t.kind == MarkupKind.text)
      c.addMarkup(t.raw, TextSegment.init);
    else {
      if (t.kind == MarkupKind.open && isExcluded(t)) {
        excluded = t.name;
        depth = 1;
      }
      c.skip(t.raw);
    }
  }
  return c.finish(TextEncoding.markup);
}

/// The texts of Word (w:t), PowerPoint (a:t) and Excel (t), without the reading aids of Excel (rPh).
SegmentedText segmentOfficeXml(string content) {
  Collector c;
  bool inText, inAid;
  foreach (t; tokenizeMarkup(content, false)) {
    if (t.name == "rPh")
      inAid = t.kind == MarkupKind.open;
    else if (t.name == "w:t" || t.name == "a:t" || t.name == "t")
      inText = t.kind == MarkupKind.open;
    if (t.kind == MarkupKind.text && inText && !inAid)
      c.addMarkup(t.raw, TextSegment.init);
    else
      c.skip(t.raw);
  }
  return c.finish(TextEncoding.markup);
}

/// <string>, <string-array> and <plurals> of Android resources. translatable="false" excludes.
SegmentedText segmentAndroid(string content) {
  auto tokens = tokenizeMarkup(content, false);
  if (!tokens.any!(t => t.name == "resources"))
    throw TranslationException.invalid("error.fileFormat", ".xml");
  Collector c;
  string group, key;
  size_t index;
  bool excluded, inItem;
  foreach (t; tokens) {
    if (t.kind == MarkupKind.open) {
      if (t.name == "string-array" || t.name == "plurals") {
        group = t.attribute("name");
        excluded = t.attribute("translatable") == "false";
        index = 0;
      } else if (t.name == "string") {
        key = t.attribute("name");
        excluded = t.attribute("translatable") == "false";
        inItem = true;
      } else if (t.name == "item" && group.length) {
        auto quantity = t.attribute("quantity");
        key = group ~ "." ~ (quantity.length ? quantity : index.to!string);
        index++;
        inItem = true;
      }
    } else if (t.kind == MarkupKind.close) {
      if (t.name == "string" || t.name == "item")
        inItem = false;
      else if (t.name == "string-array" || t.name == "plurals")
        group = "";
    }
    if (t.kind == MarkupKind.text && inItem && !excluded) {
      TextSegment s;
      s.key = key;
      c.addMarkup(t.raw, s, (string text) => unescapeQuoted(text));
    } else
      c.skip(t.raw);
  }
  return c.finish(TextEncoding.android);
}

/// \n, \", \\ and the like
private string unescapeQuoted(string raw) {
  if (!raw.canFind('\\'))
    return raw;
  auto o = appender!string;
  for (size_t i = 0; i < raw.length; i++) {
    if (raw[i] != '\\' || i + 1 >= raw.length) {
      o ~= raw[i];
      continue;
    }
    auto c = raw[++i];
    o ~= c == 'n' ? '\n' : c == 't' ? '\t' : c;
  }
  return o[];
}

/// "key" = "text"; of iOS. Comments describe the next text.
SegmentedText segmentStrings(string content) {
  Collector c;
  TextSegment next;
  size_t i;

  TranslationException wrong() {
    return TranslationException.invalid("error.fileFormat", ".strings");
  }

  /// Spaces and comments.
  void space() {
    for (;;) {
      auto start = i;
      while (i < content.length && isWhite(content[i]))
        i++;
      if (content[i .. $].startsWith("/*")) {
        auto end = content.indexOf("*/", i + 2);
        if (end < 0)
          throw wrong;
        next.note = content[i + 2 .. end].strip;
        i = end + 2;
      } else if (content[i .. $].startsWith("//")) {
        auto end = content.indexOf('\n', i);
        i = end < 0 ? content.length : end;
      }
      if (i == start)
        return;
      c.skip(content[start .. i]);
    }
  }

  string quoted() {
    if (i >= content.length || content[i] != '"')
      throw wrong;
    auto start = ++i;
    while (i < content.length && content[i] != '"')
      i += content[i] == '\\' ? 2 : 1;
    if (i >= content.length)
      throw wrong;
    return content[start .. i++];
  }

  void sign(char wanted) {
    if (i >= content.length || content[i] != wanted)
      throw wrong;
    c.skip(content[i .. ++i]);
  }

  space();
  while (i < content.length) {
    auto key = quoted();
    c.skip(`"` ~ key ~ `"`);
    next.key = unescapeQuoted(key);
    space();
    sign('=');
    space();
    auto text = quoted();
    c.skip(`"`);
    if (text.strip.length) {
      next.text = unescapeQuoted(text);
      c.add(next);
    } else
      c.skip(text);
    c.skip(`"`);
    next = TextSegment.init;
    space();
    sign(';');
    space();
  }
  return c.finish(TextEncoding.strings);
}

// ── XLIFF 1.2 ───────────────────────────────────────────────────────────────

/// Elements in a text that hold codes of the original format, not words.
private immutable string[] codeElements = ["bpt", "ept", "ph", "it"];

/// The <target> of every <trans-unit> is written from its <source>. Excluded: translate="no", and the parts in
/// <mrk mtype="protected">. targetLanguage "": the attribute stays as it is.
SegmentedText segmentXliff(string content, string targetLanguage = "") {
  auto tokens = xliffTokens(content);
  Collector c;
  size_t excluded; /// depth in excluded groups
  for (size_t i = 0; i < tokens.length; i++) {
    auto t = tokens[i];
    if (t.opens("file") && targetLanguage.length)
      c.skip(withAttribute(t.raw, "target-language", targetLanguage));
    else if (t.localName == "group" && (excluded || t.attribute("translate") == "no")) {
      excluded += t.kind == MarkupKind.open ? 1 : t.kind == MarkupKind.close ? -1 : 0;
      c.skip(t.raw);
    } else if (t.opens("trans-unit")) {
      auto end = i + tokens[i .. $].countUntil!(x => x.closes("trans-unit"));
      if (end < i || end >= tokens.length)
        throw xliffError;
      auto unit = tokens[i .. end + 1];
      if (excluded || t.attribute("translate") == "no")
        foreach (x; unit)
          c.skip(x.raw);
      else
        addUnit(c, unit);
      i = end;
    } else
      c.skip(t.raw);
  }
  return c.finish(TextEncoding.markup);
}

private TranslationException xliffError() {
  return TranslationException.invalid("error.xliffFormat");
}

private MarkupToken[] xliffTokens(string content) {
  auto tokens = tokenizeMarkup(content, false);
  auto root = tokens.find!(t => t.kind == MarkupKind.open);
  if (root.empty || root.front.localName != "xliff" || root.front.attribute("version") != "1.2")
    throw xliffError;
  return tokens;
}

/// The tokens from an opening tag to its end, in the own part of a unit (not in <alt-trans>).
private size_t[2] elementIn(const MarkupToken[] unit, string name) {
  foreach (i, t; unit) {
    if (t.opens("alt-trans"))
      break;
    if (t.kind == MarkupKind.empty && t.localName == name)
      return [i, i + 1];
    if (t.opens(name)) {
      auto length = unit[i .. $].countUntil!(x => x.closes(name));
      if (length < 0)
        throw xliffError;
      return [i, i + length + 1];
    }
  }
  return [0, 0];
}

private void addUnit(ref Collector c, const MarkupToken[] unit) {
  auto source = elementIn(unit, "source");
  if (source[1] == 0)
    throw xliffError;
  auto old = elementIn(unit, "target");
  auto segmented = elementIn(unit, "seg-source");
  auto insertAt = segmented[1] ? segmented[1] : source[1]; // the order of the elements is fixed
  TextSegment s;
  s.key = unit[0].attribute("id");
  s.textType = unit[0].attribute("sap:sc");
  auto note = elementIn(unit, "note");
  s.note = plainText(unit[note[0] .. note[1]]);
  auto width = unit[0].attribute("maxwidth");
  if (width.length && ["", "char"].canFind(unit[0].attribute("size-unit")))
    try
      s.maxLength = clamp(width.to!long, 0, 1_000_000);
    catch (ConvException) { // not a length
    }

  foreach (i, t; unit) {
    if (i == insertAt) {
      auto prefix = unit[source[0]].name[0 .. $ - unit[source[0]].localName.length];
      c.skip("<" ~ prefix ~ "target>");
      if (source[1] - source[0] > 2) {
        size_t codes, guarded;
        foreach (x; unit[source[0] + 1 .. source[1] - 1]) {
          if (codeElements.canFind(x.localName))
            codes += x.kind == MarkupKind.open ? 1 : x.kind == MarkupKind.close ? -1 : 0;
          else if (x.localName == "mrk" && (guarded || x.attribute("mtype") == "protected"))
            guarded += x.kind == MarkupKind.open ? 1 : x.kind == MarkupKind.close ? -1 : 0;
          if (x.kind == MarkupKind.text && codes == 0 && guarded == 0)
            c.addMarkup(x.raw, s);
          else
            c.skip(x.raw);
        }
      }
      c.skip("</" ~ prefix ~ "target>");
    }
    if (old[1] == 0 || i < old[0] || i >= old[1])
      c.skip(t.raw);
  }
}

private string plainText(const MarkupToken[] tokens) {
  return tokens.filter!(t => t.kind == MarkupKind.text).map!(t => decodedText(t.raw)).join.strip;
}

/// A file with translations, e.g. for a company MLTR.
struct XliffFile {
  string sourceLanguage, targetLanguage;
  string objectName, collection, domainName, developer, description; /// metadata of the header
  MltrUnit[] units;
}

/// Several <file> elements of one XLIFF text become several files.
XliffFile[] readXliff(string content) {
  auto tokens = xliffTokens(content);
  XliffFile[] files;
  string meta; /// open metadata element
  for (size_t i = 0; i < tokens.length; i++) {
    auto t = tokens[i];
    if (t.opens("file")) {
      files ~= XliffFile(normalizeLanguage(t.attribute("source-language")), normalizeLanguage(t.attribute("target-language")));
      continue;
    }
    if (files.length == 0)
      continue;
    auto file = &files[$ - 1];
    if (t.opens("trans-unit")) {
      auto length = tokens[i .. $].countUntil!(x => x.closes("trans-unit"));
      if (length < 0)
        throw xliffError;
      auto unit = tokens[i .. i + length];
      auto source = elementIn(unit, "source"), target = elementIn(unit, "target");
      file.units ~= MltrUnit(t.attribute("id"), plainText(unit[source[0] .. source[1]]), plainText(unit[target[0] .. target[1]]),
        t.attribute("sap:sc"), t.attribute("restype"));
      i += length;
    } else if (t.kind == MarkupKind.open)
      meta = t.localName;
    else if (t.kind == MarkupKind.close)
      meta = "";
    else if (t.kind == MarkupKind.text && meta.length) {
      auto text = decodedText(t.raw).strip;
      if (meta == "object-name")
        file.objectName = text;
      else if (meta == "collection")
        file.collection = text;
      else if (meta == "domain")
        file.domainName = text.toUpper;
      else if (meta == "developer")
        file.developer = text;
      else if (meta == "description")
        file.description = text;
    }
  }
  if (files.length == 0)
    throw xliffError;
  return files;
}

// ── tests ───────────────────────────────────────────────────────────────────

version (unittest) {
  private string shout(const TextSegment s) @safe {
    return s.text.toUpper;
  }

  private string same(const TextSegment s) @safe {
    return s.text;
  }
}

/// .properties: annotations, escapes, continued lines
unittest {
  auto text = "# SAP\n\n#XBUT,20: Saves the order\nbutton.save = Save\nempty=\na\\ b : x \\\n   y\\u00e4\\n\r\nlast=\\\\z";
  auto s = segmentsOfFile(FileType.properties, text);
  assert(s.segments.map!(x => x.key).array == ["button.save", "a%20b", "last"], s.segments.map!(x => x.key).join("|"));
  assert(s.segments[0].textType == "XBUT" && s.segments[0].maxLength == 20 && s.segments[0].note == "Saves the order");
  assert(s.segments[1].text == "x yä\n" && s.segments[1].textType == "" && s.segments[2].text == `\z`);
  assert(s.render(toDelegate(&shout)) == "# SAP\n\n#XBUT,20: Saves the order\nbutton.save = SAVE\nempty=\na\\ b : X YÄ\\n\r\nlast=\\\\Z");
  assert(segmentsOfFile(FileType.properties, "a=ä😀", "", true).render(toDelegate(&same)) == `a=\u00E4\uD83D\uDE00`);
  assert(segmentsOfFile(FileType.properties, `a=\uD83D\uDE00`).segments[0].text == "😀");
  assert(failsWith(TranslationErrorKind.invalid, () { segmentsOfFile(FileType.properties, `a=\uZZZZ`); }));
  foreach (edge; ["", "a", "a=", "=", "\\", "a=b\\", "a=\\\r\n b"])
    cast(void) segmentsOfFile(FileType.properties, edge);
}

/// JSON, Android, iOS
unittest {
  auto json = `{"a": {"b c": ["x", "y"]}, "n": 1, "e": "", "z": "q\"r"}`;
  auto s = segmentsOfFile(FileType.json, json);
  assert(s.segments.map!(x => x.key).array == ["a.b%20c.0", "a.b%20c.1", "z"]);
  assert(s.render(toDelegate(&shout)) == `{"a": {"b c": ["X", "Y"]}, "n": 1, "e": "", "z": "Q\"R"}`);

  auto android = `<?xml version="1.0"?><resources><string name="ok">It\'s &amp; <b>fine</b></string><string name="v" translatable="false">1</string>`
    ~ `<plurals name="n"><item quantity="one">day</item><item quantity="other">days</item></plurals></resources>`;
  s = segmentsOfFile(FileType.androidXml, android);
  assert(s.segments.map!(x => x.key).array == ["ok", "ok#2", "n.one", "n.other"] && s.segments[0].text == "It's &");
  assert(s.render(toDelegate(&same)) == android, s.render(toDelegate(&same)));
  assert(failsWith(TranslationErrorKind.invalid, () { segmentsOfFile(FileType.androidXml, "<x></x>"); }));

  auto strings = "/* Saves */\n\"save\" = \"Save \\\"it\\\"\";\n// x\n\"c\"=\"Cancel\";\n";
  s = segmentsOfFile(FileType.iosStrings, strings);
  assert(s.segments[0].note == "Saves" && s.segments[0].text == `Save "it"` && s.segments[1].key == "c");
  assert(s.render(toDelegate(&same)) == strings);
  foreach (bad; [`"a"`, `"a" = "b"`, `a = b;`, `/* x`])
    assert(failsWith(TranslationErrorKind.invalid, () { segmentsOfFile(FileType.iosStrings, bad); }), bad);
  auto twice = segmentsOfFile(FileType.properties, "a=1\na=2");
  assert(twice.segments[1].key == "a#2");
  auto longKeys = segmentsOfFile(FileType.properties, "ä".replicate(300) ~ "=1");
  assert(longKeys.segments[0].key.length <= 200);
}

/// HTML and the XML of Office files
unittest {
  auto html = `<p title="t">Save <b translate="no">SAP <b>x</b></b> &amp; go&nbsp;on &foo; </p><style>a{}</style><span class="x notranslate">id</span>`;
  auto s = segmentHtml(html);
  assert(s.segments.map!(x => x.text).array == ["Save", "& go\u00A0on"], s.segments.map!(x => x.text).join("|"));
  assert(s.render(toDelegate(&shout)) == html.replace("Save", "SAVE").replace("go&nbsp;on", "GO\u00A0ON"));
  auto word = `<w:p><w:r><w:t xml:space="preserve">Save </w:t></w:r><w:instrText>PAGE</w:instrText></w:p>`;
  assert(segmentOfficeXml(word).render(toDelegate(&shout)) == word.replace("Save", "SAVE"));
  auto sheet = `<sst><si><t>Name</t><rPh><t>aid</t></rPh></si></sst>`;
  assert(segmentOfficeXml(sheet).segments.length == 1);
}

/// XLIFF: targets are added or replaced, protected parts stay
unittest {
  auto xliff = `<xliff version="1.2"><file source-language="en" target-language="de"><body><trans-unit id="a" maxwidth="9" sap:sc="XBUT"><source>Save</source>`
    ~ `<target>old</target><note>n</note></trans-unit><trans-unit id="b"><source>The <mrk mtype="protected">cart</mrk> is<ph id="1">{0}</ph></source></trans-unit>`
    ~ `<trans-unit id="c" translate="no"><source>x</source></trans-unit></body></file></xliff>`;
  auto s = segmentsOfFile(FileType.xliff, xliff, "fr");
  assert(s.segments.map!(x => x.key).array == ["a", "b", "b#2"] && s.segments[0].maxLength == 9 && s.segments[0].textType == "XBUT" && s.segments[0].note == "n");
  auto done = s.render(toDelegate(&shout));
  assert(done.canFind(`target-language="fr"`) && done.canFind(`<source>Save</source><target>SAVE</target><note>`) && !done.canFind("old"));
  assert(done.canFind(`<target>THE <mrk mtype="protected">cart</mrk> IS<ph id="1">{0}</ph></target>`), done);
  foreach (bad; ["", "x", "<a></a>", `<xliff version="2.0"></xliff>`, `<xliff version="1.2"><file><trans-unit id="a"><source>x</file></xliff>`])
    assert(failsWith(TranslationErrorKind.invalid, () { segmentsOfFile(FileType.xliff, bad); }), bad);

  auto files = readXliff(`<?xml version="1.0"?><xliff version="1.2"><file source-language="en" target-language="de"><header><m:metadata><object-name>o</object-name>`
      ~ `<domain>CA</domain></m:metadata></header><body><trans-unit id="a" sap:sc="XMIT"><source>Exit</source><target>Be<g id="1">enden</g></target></trans-unit>`
      ~ `<trans-unit id="b"><source>x</source></trans-unit></body></file></xliff>`);
  assert(files.length == 1 && files[0].domainName == "CA" && files[0].objectName == "o");
  assert(files[0].units[0] == MltrUnit("a", "Exit", "Beenden", "XMIT", "") && files[0].units[1].target == "");
}
