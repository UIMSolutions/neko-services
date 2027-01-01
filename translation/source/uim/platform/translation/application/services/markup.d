/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// XML and HTML as a flat list of tokens, for texts that change inside of markup that stays as it is.
/// Entities of a document type are not expanded and nothing is loaded.
module uim.platform.translation.application.services.markup;

import std.ascii : isWhite;
import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

enum MarkupKind {
  text,
  open,
  close,
  empty, /// <x/>
  other /// comments, CDATA, declarations; script and style of HTML
}

struct MarkupToken {
  MarkupKind kind;
  string raw; /// as it is in the source
  string name; /// of a tag; HTML: in small letters

  /// The name without the prefix of its namespace.
  string localName() const {
    auto colon = name.indexOf(':');
    return colon < 0 ? name : name[colon + 1 .. $];
  }

  bool opens(string wanted) const {
    return kind == MarkupKind.open && localName == wanted;
  }

  bool closes(string wanted) const {
    return kind == MarkupKind.close && localName == wanted;
  }

  string attribute(string wanted) const {
    return attributeOf(raw, wanted);
  }
}

/// The joined raw texts of the tokens are the source again.
/// Throws invalid for XML with a tag that does not end; in HTML it is text.
MarkupToken[] tokenizeMarkup(string s, bool html) {
  MarkupToken[] tokens;
  size_t i;

  void other(string end, size_t from) {
    auto at = s.indexOf(end, from);
    auto stop = at < 0 ? s.length : at + end.length;
    if (at < 0 && !html)
      throw markupError;
    tokens ~= MarkupToken(MarkupKind.other, s[i .. stop]);
    i = stop;
  }

  while (i < s.length) {
    auto rest = s[i .. $];
    if (rest[0] != '<' || (html && rest.length > 1 && rest[1] != '/' && rest[1] != '!' && rest[1] != '?' && !isNameStart(rest[1]))) {
      auto next = s.indexOf('<', i + 1);
      auto stop = next < 0 ? s.length : next;
      tokens ~= MarkupToken(MarkupKind.text, s[i .. stop]);
      i = stop;
      continue;
    }
    if (rest.startsWith("<!--")) {
      other("-->", i + 4);
      continue;
    }
    if (rest.startsWith("<![CDATA[")) {
      other("]]>", i);
      continue;
    }
    if (rest.startsWith("<?")) {
      other(html ? ">" : "?>", i);
      continue;
    }
    auto stop = endOfTag(s, i);
    if (stop == 0) {
      if (!html)
        throw markupError;
      tokens ~= MarkupToken(MarkupKind.text, s[i .. $]);
      break;
    }
    auto raw = s[i .. stop];
    i = stop;
    if (raw.startsWith("<!")) {
      if (!html && raw.canFind('[')) // an internal subset: entities are not supported
        throw markupError;
      tokens ~= MarkupToken(MarkupKind.other, raw);
      continue;
    }
    auto closing = raw.length > 2 && raw[1] == '/';
    size_t from = closing ? 2 : 1, to = from;
    while (to < raw.length && !isWhite(raw[to]) && raw[to] != '>' && raw[to] != '/')
      to++;
    auto name = raw[from .. to];
    if (name.length == 0 && !html)
      throw markupError;
    if (html)
      name = name.toLower;
    auto kind = closing ? MarkupKind.close : raw.endsWith("/>") || (html && voidElements.canFind(name)) ? MarkupKind.empty : MarkupKind.open;
    tokens ~= MarkupToken(kind, raw, name);
    if (html && kind == MarkupKind.open && rawElements.canFind(name)) { // no markup inside
      auto end = indexOfIgnoringCase(s, "</" ~ name, i);
      tokens ~= MarkupToken(MarkupKind.other, s[i .. end]);
      i = end;
    }
  }
  return tokens;
}

private immutable string[] voidElements = [
  "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"
];
private immutable string[] rawElements = ["script", "style"];

private TranslationException markupError() {
  return TranslationException.invalid("error.markup");
}

private bool isNameStart(char c) pure nothrow @nogc {
  return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z');
}

/// Behind the ">" of a tag, which may have one in its attributes; 0 without an end.
private size_t endOfTag(string s, size_t start) pure nothrow @nogc {
  char quote = 0;
  for (size_t i = start + 1; i < s.length; i++) {
    auto c = s[i];
    if (quote) {
      if (c == quote)
        quote = 0;
    } else if (c == '"' || c == '\'')
      quote = c;
    else if (c == '>')
      return i + 1;
  }
  return 0;
}

private size_t indexOfIgnoringCase(string s, string wanted, size_t from) {
  for (auto i = from; i + wanted.length <= s.length; i++)
    if (s[i] == '<' && s[i .. i + wanted.length].toLower == wanted)
      return i;
  return s.length;
}

/// Start and end of the value of an attribute, without quotes; both 0 if it is not there.
private size_t[2] findAttribute(string tag, string wanted) {
  size_t i = 1;
  while (i < tag.length && !isWhite(tag[i]) && tag[i] != '>')
    i++;
  while (i < tag.length) {
    while (i < tag.length && (isWhite(tag[i]) || tag[i] == '/'))
      i++;
    auto start = i;
    while (i < tag.length && !isWhite(tag[i]) && tag[i] != '=' && tag[i] != '>' && tag[i] != '/')
      i++;
    auto name = tag[start .. i];
    if (name.length == 0)
      break;
    while (i < tag.length && isWhite(tag[i]))
      i++;
    if (i >= tag.length || tag[i] != '=')
      continue;
    i++;
    while (i < tag.length && isWhite(tag[i]))
      i++;
    if (i >= tag.length)
      break;
    size_t from = i, to;
    if (tag[i] == '"' || tag[i] == '\'') {
      auto end = tag.indexOf(tag[i], i + 1);
      if (end < 0)
        break;
      from = i + 1;
      to = end;
      i = end + 1;
    } else {
      while (i < tag.length && !isWhite(tag[i]) && tag[i] != '>')
        i++;
      to = i;
    }
    if (name == wanted)
      return [from, to];
  }
  return [0, 0];
}

string attributeOf(string tag, string wanted) {
  auto at = findAttribute(tag, wanted);
  return at[1] == 0 ? "" : decodedText(tag[at[0] .. at[1]]);
}

/// The tag with an attribute replaced or added.
string withAttribute(string tag, string name, string value) {
  auto encoded = encodeMarkup(value).replace(`"`, "&quot;");
  auto at = findAttribute(tag, name);
  if (at[1] > 0)
    return tag[0 .. at[0]] ~ encoded ~ tag[at[1] .. $];
  auto end = tag.endsWith("/>") ? tag.length - 2 : tag.length - 1;
  return tag[0 .. end].stripRight ~ " " ~ name ~ `="` ~ encoded ~ `"` ~ tag[end .. $];
}

// ── entities ────────────────────────────────────────────────────────────────

/// Names of the characters 160 to 255.
private immutable string[] latinEntities = [
  "nbsp", "iexcl", "cent", "pound", "curren", "yen", "brvbar", "sect", "uml", "copy", "ordf", "laquo", "not", "shy", "reg", "macr", "deg",
  "plusmn", "sup2", "sup3", "acute", "micro", "para", "middot", "cedil", "sup1", "ordm", "raquo", "frac14", "frac12", "frac34", "iquest",
  "Agrave", "Aacute", "Acirc", "Atilde", "Auml", "Aring", "AElig", "Ccedil", "Egrave", "Eacute", "Ecirc", "Euml", "Igrave", "Iacute", "Icirc",
  "Iuml", "ETH", "Ntilde", "Ograve", "Oacute", "Ocirc", "Otilde", "Ouml", "times", "Oslash", "Ugrave", "Uacute", "Ucirc", "Uuml", "Yacute",
  "THORN", "szlig", "agrave", "aacute", "acirc", "atilde", "auml", "aring", "aelig", "ccedil", "egrave", "eacute", "ecirc", "euml", "igrave",
  "iacute", "icirc", "iuml", "eth", "ntilde", "ograve", "oacute", "ocirc", "otilde", "ouml", "divide", "oslash", "ugrave", "uacute", "ucirc",
  "uuml", "yacute", "thorn", "yuml"
];

/// The character of an entity ("amp", "#x20AC"), or 0.
private dchar characterOf(string entity) {
  switch (entity) {
  case "amp":
    return '&';
  case "lt":
    return '<';
  case "gt":
    return '>';
  case "quot":
    return '"';
  case "apos":
    return '\'';
  case "ndash":
    return '–';
  case "mdash":
    return '—';
  case "hellip":
    return '…';
  case "euro":
    return '€';
  case "lsquo":
    return '‘';
  case "rsquo":
    return '’';
  case "ldquo":
    return '“';
  case "rdquo":
    return '”';
  case "bdquo":
    return '„';
  default:
  }
  if (entity.length > 1 && entity[0] == '#') {
    import std.utf : isValidDchar;

    try {
      auto code = entity[1] == 'x' || entity[1] == 'X' ? entity[2 .. $].to!uint(16) : entity[1 .. $].to!uint;
      return code >= ' ' && isValidDchar(code) ? cast(dchar) code : 0;
    } catch (ConvException)
      return 0;
  }
  auto at = latinEntities.countUntil(entity);
  return at < 0 ? 0 : cast(dchar)(160 + at);
}

/// Passes the parts of a raw text: decoded texts, and entities that are unknown as they are.
void decodeMarkup(string raw, scope void delegate(string text, bool unknownEntity) @safe part) {
  auto text = appender!string;
  size_t i;
  while (i < raw.length) {
    auto amp = raw.indexOf('&', i);
    if (amp < 0) {
      text ~= raw[i .. $];
      break;
    }
    text ~= raw[i .. amp];
    auto end = raw.indexOf(';', amp);
    if (end < 0 || end - amp > 12 || raw[amp + 1 .. end].any!(c => isWhite(c) || c == '&')) {
      text ~= '&';
      i = amp + 1;
      continue;
    }
    i = end + 1;
    if (auto c = characterOf(raw[amp + 1 .. end]))
      text ~= c;
    else {
      if (text[].length)
        part(text[], false);
      text = appender!string;
      part(raw[amp .. i], true);
    }
  }
  if (text[].length)
    part(text[], false);
}

/// Everything decoded; unknown entities stay.
string decodedText(string raw) {
  string result;
  decodeMarkup(raw, (string text, bool unknown) { result ~= text; });
  return result;
}

string encodeMarkup(string text) {
  auto o = appender!string;
  foreach (char c; text)
    switch (c) {
    case '&':
      o ~= "&amp;";
      break;
    case '<':
      o ~= "&lt;";
      break;
    case '>':
      o ~= "&gt;";
      break;
    default:
      if (c >= ' ' || c == '\n' || c == '\t' || c == '\r') // others are not allowed in XML
        o ~= c;
    }
  return o[];
}

///
unittest {
  auto html = `<!DOCTYPE html><P class="a>b">1 < 2 &amp; <br>x<script>if (a<b) "</p>"</SCRIPT><!-- <i> --></p>`;
  auto tokens = tokenizeMarkup(html, true);
  assert(tokens.map!(t => t.raw).join == html && tokens[1].name == "p" && tokens[1].attribute("class") == "a>b");
  assert(tokens.canFind!(t => t.kind == MarkupKind.other && t.raw == `if (a<b) "</p>"`) && tokens.canFind!(t => t.kind == MarkupKind.empty && t.name == "br"));
  auto xml = `<?xml version="1.0"?><a:b x='1'><![CDATA[<c>]]></a:b><d/>`;
  tokens = tokenizeMarkup(xml, false);
  assert(tokens.map!(t => t.raw).join == xml && tokens[1].opens("b") && tokens[1].attribute("x") == "1" && tokens[$ - 1].kind == MarkupKind.empty);
  foreach (bad; ["<a", "<!-- x", `<a b="1>`, `<!DOCTYPE x [<!ENTITY a "b">]>`, "< >"])
    assert(failsWith(TranslationErrorKind.invalid, () { tokenizeMarkup(bad, false); }), bad);
  cast(void) tokenizeMarkup("a < b <", true);
  assert(withAttribute(`<file a="1" target-language="de">`, "target-language", "fr") == `<file a="1" target-language="fr">`);
  assert(withAttribute(`<file a="1"/>`, "b", `"<`) == `<file a="1" b="&quot;&lt;"/>`);
  assert(decodedText("a &amp; b &#228;&#x20AC;&uuml; &foo; c & d") == "a & b ä€ü &foo; c & d" && encodeMarkup("<&\x01") == "&lt;&amp;");
}
