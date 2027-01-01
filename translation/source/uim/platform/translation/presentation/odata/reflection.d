/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Entity and result declarations → EDM properties, at compile time.
module uim.platform.translation.presentation.odata.reflection;

import std.traits : FieldNameTuple;
import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

/// Attributes holding a std time (long): an ISO time in rows.
enum string[] timeAttributes = ["lastTranslatedAt", "translatedAt", "startedAt", "completedAt", "activatedAt"];

/// Members every entity has; the model declares them separately.
enum string[] auditAttributes = ["tenantId", "id", "createdBy", "createdAt", "updatedBy", "updatedAt"];

/// A list of value objects, e.g. TextTranslation[].
enum bool isRecordList(M) = is(M == S[], S) && is(S == struct);

/// "qualityScore" → "Quality Score"
string labelOf(string name) pure {
  string label;
  foreach (i, char c; name) {
    if (i > 0 && c >= 'A' && c <= 'Z')
      label ~= ' ';
    label ~= i == 0 && c >= 'a' && c <= 'z' ? cast(char)(c - 32) : c;
  }
  return label;
}

/// The EDM property of a member of type M.
ODataPropertyDef propertyDefOf(M)(string name) {
  ODataPropertyDef p;
  p.name = name;
  p.label = labelOf(name);
  static if (is(M == string[]))
    p.collection = true;
  else static if (isRecordList!M) {
    p.collection = true;
    p.type = odataNamespace ~ "." ~ typeof(M.init[0]).stringof;
  } else static if (is(M == bool))
    p.type = Edm.boolean;
  else static if (!is(M == enum) && (is(M : long)))
    p.type = timeAttributes.canFind(name) ? Edm.dateTimeOffset : Edm.int32;
  return p;
}

/// Declares every member of T; lists of texts also as one text.
ODataEntitySetDef describe(T)(ODataEntitySetDef set) {
  static foreach (name; FieldNameTuple!T)
    static if (!auditAttributes.canFind(name)) {
      set.add(propertyDefOf!(typeof(__traits(getMember, T, name)))(name));
      static if (is(typeof(__traits(getMember, T, name)) == string[]))
        set.property(name ~ "Text", Edm.string_, labelOf(name)).computed(name ~ "Text");
    }
  return set;
}

/// Declares the complex type T.
void complexTypeOf(T)(ODataServiceModel m) {
  auto type = m.complexType(T.stringof);
  static foreach (name; FieldNameTuple!T)
    type.properties ~= propertyDefOf!(typeof(__traits(getMember, T, name)))(name);
}

///
unittest {
  assert(labelOf("qualityScore") == "Quality Score" && labelOf("name") == "Name");
  assert(propertyDefOf!long("completedAt").type == Edm.dateTimeOffset && propertyDefOf!long("textCount").type == Edm.int32);
  assert(propertyDefOf!(TextTranslation[])("translations").edmType == "Collection(uim.translation.TextTranslation)");
}
