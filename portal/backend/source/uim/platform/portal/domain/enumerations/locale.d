/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Languages of the web interface.
module uim.platform.portal.domain.enumerations.locale;

@safe:

enum Locale : string {
  en = "en",
  de = "de",
}

immutable Locale[] supportedLocales = [Locale.en, Locale.de];

/// Parse a language tag ("de", "de-CH", "EN"); false if unsupported.
bool tryParseLocale(string tag, out Locale locale) pure {
  import std.string : toLower;
  import std.algorithm : findSplitBefore;

  auto primary = tag.toLower.findSplitBefore("-")[0].findSplitBefore("_")[0];
  foreach (l; supportedLocales)
    if (cast(string) l == primary) {
      locale = l;
      return true;
    }
  return false;
}

///
unittest {
  Locale l;
  assert(tryParseLocale("de-CH", l) && l == Locale.de);
  assert(tryParseLocale("EN", l) && l == Locale.en);
  assert(!tryParseLocale("fr", l));
}
