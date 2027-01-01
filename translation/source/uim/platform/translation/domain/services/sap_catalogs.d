/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The catalogues of the SAP compatible API: domain groups, text types and language codes with a region.
module uim.platform.translation.domain.services.sap_catalogs;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// A group of subject areas.
struct DomainGroup {
  string id; /// e.g. "05"
  string name;
  string[] domains; /// ids of the subject areas
}

immutable DomainGroup[] domainGroups = [
  DomainGroup("02", "Sales", ["SA", "CS", "MK", "RE"]), DomainGroup("03", "Logistics", ["LO", "SC", "MA"]),
  DomainGroup("04", "People Management", ["HR", "ED"]), DomainGroup("05", "Financials", ["FI", "BA"]),
  DomainGroup("06", "Analytics"), DomainGroup("07", "Technology", ["IT", "TC"]), DomainGroup("08", "General", ["LE", "TR"]),
  DomainGroup("09", "Industries", ["AU", "EN", "GV", "HC", "IN"]),
];

bool isDomainGroup(string id) {
  return domainGroups.any!(g => g.id == id);
}

/// Is terminology of one subject area or group meant for another one? "" is meant for all.
bool domainApplies(string ofTerm, string wanted) {
  return ofTerm.length == 0 || ofTerm == wanted || domainGroups.any!(g => (g.id == wanted && g.domains.canFind(ofTerm))
      || (g.id == ofTerm && g.domains.canFind(wanted)));
}

/// A text type of SAP products and the kind of text it stands for.
struct SapTextType {
  string id;
  string name;
  TextType type;
}

immutable SapTextType[] sapTextTypes = [
  SapTextType("DTEL", "Data Elements", TextType.uiText), SapTextType("FLD", "Field Label", TextType.uiText),
  SapTextType("MESS", "Messages", TextType.errorMessage), SapTextType("MSAG", "Message Classes", TextType.errorMessage),
  SapTextType("PBUT", "Pushbuttons", TextType.uiText), SapTextType("SYAG", "System Log Messages", TextType.log),
  SapTextType("TITL", "Title", TextType.reportTitle), SapTextType("TTIT", "Tab Titles", TextType.uiText),
  SapTextType("UI5T", "SAPUI5 Text Elements", TextType.uiText), SapTextType("XACT", "Text with explicit importance for accessibility", TextType.uiText),
  SapTextType("XALT", "Alternative text", TextType.tooltip), SapTextType("XBUT", "Button text", TextType.uiText),
  SapTextType("XCAP", "Caption", TextType.uiText), SapTextType("XCKL", "Checkbox text", TextType.uiText),
  SapTextType("XCOL", "Column header", TextType.uiText), SapTextType("XFLD", "Field label", TextType.uiText),
  SapTextType("XGRP", "Group title", TextType.uiText), SapTextType("XHED", "Heading", TextType.reportTitle),
  SapTextType("XLNK", "Hyperlink", TextType.uiText), SapTextType("XLOG", "Log entry", TextType.log),
  SapTextType("XLST", "List box entry", TextType.uiText), SapTextType("XMIT", "Menu item", TextType.uiText),
  SapTextType("XMSG", "Message text", TextType.errorMessage), SapTextType("XRBL", "Radio button", TextType.uiText),
  SapTextType("XSEL", "Selection", TextType.uiText), SapTextType("XTBS", "Tab strip text", TextType.uiText),
  SapTextType("XTIT", "Table title", TextType.reportTitle), SapTextType("XTOL", "Tooltip", TextType.tooltip),
  SapTextType("XTXT", "General text", TextType.uiText), SapTextType("YDES", "Description", TextType.documentation),
  SapTextType("YEXP", "Explanation", TextType.documentation), SapTextType("YINS", "Instruction", TextType.documentation),
  SapTextType("YMSG", "Message text, long", TextType.errorMessage), SapTextType("YTXT", "General text, long", TextType.documentation),
];

/// "XTOL" → tooltip; unknown codes are labels.
TextType textTypeOfCode(string code) {
  auto found = sapTextTypes.find!(t => t.id == code);
  return found.length ? found[0].type : TextType.uiText;
}

/// Does a text look like the code of a text type ("XBUT")?
bool isTextTypeCode(string code) {
  return code.length >= 3 && code.length <= 4 && code.all!(c => (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9'));
}

/// Regions of the codes, where they are not the language in capitals.
private immutable string[2][] regions = [
  ["af", "ZA"], ["ar", "SA"], ["bn", "BD"], ["ca", "ES"], ["cnr", "ME"], ["cs", "CZ"], ["da", "DK"], ["el", "GR"], ["en", "US"],
  ["et", "EE"], ["eu", "ES"], ["fa", "IR"], ["gl", "ES"], ["he", "IL"], ["hi", "IN"], ["ja", "JP"], ["ko", "KR"], ["lb", "LU"],
  ["ms", "MY"], ["nb", "NO"], ["pt", "BR"], ["sl", "SI"], ["sq", "AL"], ["sv", "SE"], ["sw", "KE"], ["uk", "UA"], ["ur", "PK"],
  ["vi", "VN"], ["zh", "CN"]
];

/// "bg" → "bg-BG", "ja" → "ja-JP"; codes with a region stay.
string regionalCode(string tag) {
  if (tag.canFind('-'))
    return tag;
  foreach (r; regions)
    if (r[0] == tag)
      return tag ~ "-" ~ r[1];
  return tag ~ "-" ~ tag.toUpper;
}

/// The codes of SAP that this service names differently.
string languageOfSapCode(string code) {
  auto tag = normalizeLanguage(code);
  return tag == "no" || tag == "no-NO" ? "nb" : tag;
}

///
unittest {
  assert(domainGroups.map!(g => g.domains.dup).join.all!(d => translationDomains.any!(t => t.id == d)));
  assert(translationDomains.all!(t => domainGroups.count!(g => g.domains.canFind(t.id)) == 1), "every subject area is in one group");
  assert(domainApplies("", "FI") && domainApplies("FI", "05") && domainApplies("05", "FI") && !domainApplies("HR", "05") && !domainApplies("FI", ""));
  assert(textTypeOfCode("XTOL") == TextType.tooltip && textTypeOfCode("????") == TextType.uiText && isTextTypeCode("UI5T") && !isTextTypeCode("x"));
  assert(regionalCode("bg") == "bg-BG" && regionalCode("ja") == "ja-JP" && regionalCode("pt-PT") == "pt-PT" && languageOfSapCode("NO") == "nb");
}
