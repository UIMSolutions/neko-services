/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Locale-aware formatting of dates and sizes for the templates.
module uim.platform.portal.presentation.web.format;

import std.format : format;
import uim.platform.portal.domain;

@safe:

/// "23.12.2026 14:05" (de) or "2026-12-23 14:05" (en), local time; "–" for 0.
string formatDateTime(long stdTime, Locale locale) @trusted {
  import std.datetime.systime : SysTime;

  if (stdTime == 0)
    return "–";
  auto t = SysTime(stdTime);
  if (locale == Locale.de)
    return format("%02d.%02d.%04d %02d:%02d", t.day, cast(int) t.month, t.year, t.hour, t.minute);
  return format("%04d-%02d-%02d %02d:%02d", t.year, cast(int) t.month, t.day, t.hour, t.minute);
}

/// "1.5 MB" (en) or "1,5 MB" (de).
string formatBytes(ulong bytes, Locale locale) {
  import std.array : replace;

  static immutable units = ["B", "KB", "MB", "GB", "TB"];
  if (bytes < 1024)
    return format("%d B", bytes);
  double v = bytes;
  size_t u;
  while (v >= 1024 && u + 1 < units.length) {
    v /= 1024;
    u++;
  }
  auto s = format(v >= 100 ? "%.0f %s" : "%.1f %s", v, units[u]);
  return locale == Locale.de ? s.replace(".", ",") : s;
}

/// Tabler icon for a content type.
string fileIcon(string contentType) pure {
  import std.algorithm : startsWith, canFind;

  if (contentType.startsWith("image/"))
    return "ti-photo";
  if (contentType.startsWith("video/"))
    return "ti-movie";
  if (contentType.startsWith("audio/"))
    return "ti-music";
  if (contentType == "application/pdf")
    return "ti-file-type-pdf";
  if (contentType.canFind("zip") || contentType.canFind("compressed"))
    return "ti-file-zip";
  if (contentType.startsWith("text/") || contentType.canFind("json") || contentType.canFind("xml"))
    return "ti-file-text";
  if (contentType.canFind("spreadsheet") || contentType.canFind("excel"))
    return "ti-file-spreadsheet";
  if (contentType.canFind("word") || contentType.canFind("document"))
    return "ti-file-word";
  return "ti-file";
}

///
unittest {
  assert(formatBytes(512, Locale.en) == "512 B");
  assert(formatBytes(1536, Locale.en) == "1.5 KB");
  assert(formatBytes(1536, Locale.de) == "1,5 KB");
  assert(formatBytes(25 * 1024 * 1024, Locale.de) == "25,0 MB");
  assert(formatDateTime(0, Locale.de) == "–");
  assert(fileIcon("image/png") == "ti-photo" && fileIcon("application/pdf") == "ti-file-type-pdf");
}
