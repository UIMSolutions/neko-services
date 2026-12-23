/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Business rules for names, slugs and file names.
module uim.platform.portal.domain.services.validators;

import std.algorithm : all, canFind;
import std.ascii : isAlphaNum, isLower, isDigit;
import std.string : strip, toLower;
import uim.platform.portal.domain.exceptions;

@safe:

/// Lower-case letters, digits and "-", 2–64 characters, not starting with "-".
bool isValidSlug(string s) pure {
  return s.length >= 2 && s.length <= 64 && s[0] != '-'
    && s.all!(c => (c.isLower && c < 128) || c.isDigit || c == '-');
}

/// Lower-case letters, digits, ".", "_", "-", 3–32 characters.
bool isValidUsername(string s) pure {
  return s.length >= 3 && s.length <= 32
    && s.all!(c => (c.isLower && c < 128) || c.isDigit || c == '.' || c == '_' || c == '-');
}

/// At least 10 characters with a letter and a digit.
bool isStrongPassword(string s) pure {
  import std.ascii : isAlpha;

  return s.length >= 10 && s.canFind!(c => c.isAlpha) && s.canFind!(c => c.isDigit);
}

/// Strip directories and control characters from an uploaded file name.
string sanitizeFileName(string name) pure {
  import std.string : lastIndexOf;

  auto i = name.lastIndexOf('/');
  if (i >= 0)
    name = name[i + 1 .. $];
  i = name.lastIndexOf('\\');
  if (i >= 0)
    name = name[i + 1 .. $];
  string result;
  foreach (dchar c; name)
    if (c >= 0x20 && c != 0x7f && c != '"' && c != '<' && c != '>' && c != ':' && c != '|' && c != '?' && c != '*')
      result ~= c;
  result = result.strip;
  if (result == "." || result == "..")
    result = "";
  if (result.length > 200)
    result = result[0 .. 200];
  return result;
}

/// Normalize a virtual folder: "a/b" segments of letters, digits, "-", "_", ".".
string normalizeFolder(string folder) pure {
  import std.array : join, split;

  string[] parts;
  foreach (p; folder.strip.split('/')) {
    p = p.strip;
    if (p.length == 0)
      continue;
    validate(p != "." && p != ".." && p.all!(c => c.isAlphaNum || c == '-' || c == '_' || c == '.'),
      "invalid folder name: " ~ p, "error.folder");
    parts ~= p;
  }
  validate(parts.length <= 8, "folder is nested too deep", "error.folder");
  return parts.join("/");
}

///
unittest {
  assert(isValidSlug("my-site") && !isValidSlug("-x") && !isValidSlug("A") && !isValidSlug("ä-x"));
  assert(isValidUsername("jane.doe") && !isValidUsername("Jo"));
  assert(isStrongPassword("secret12345") && !isStrongPassword("short1"));
  assert(sanitizeFileName("../../etc/passwd") == "passwd");
  assert(sanitizeFileName("C:\\x\\report<1>.pdf") == "report1.pdf");
  assert(sanitizeFileName("..") == "");
  assert(normalizeFolder(" docs//2026/ ") == "docs/2026");
  bool thrown;
  try
    normalizeFolder("../x");
  catch (ValidationException)
    thrown = true;
  assert(thrown);
}
