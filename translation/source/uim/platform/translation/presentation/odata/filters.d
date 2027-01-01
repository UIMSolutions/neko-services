/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Simple conditions (attribute = value) of REST queries and commands → $filter.
module uim.platform.translation.presentation.odata.filters;

import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

/// The conditions joined by "and". Lists match if they contain the value;
/// projectId also accepts the name of the project. Unknown attributes and
/// values of a wrong type are refused (400).
string filterOf(const ODataEntitySetDef set, const string[string] conditions) {
  string[] parts;
  foreach (name; conditions.keys.sort) {
    const value = conditions[name].strip;
    auto quoted = "'" ~ value.replace("'", "''") ~ "'";
    auto def = set.propertyOf(name);
    if (def.name.length == 0 || !def.isPrimitive)
      throw EntitySetException.invalid("Unknown property '" ~ name ~ "' of " ~ set.entityType);
    if (def.collection)
      parts ~= "contains(" ~ name ~ "Text," ~ quoted ~ ")";
    else if (name == "projectId" && set.hasProperty("projectName"))
      parts ~= "(projectId eq " ~ quoted ~ " or projectName eq " ~ quoted ~ ")";
    else if (def.type == Edm.string_)
      parts ~= name ~ " eq " ~ quoted;
    else {
      import std.ascii : isDigit;

      auto digits = value.startsWith("-") ? value[1 .. $] : value;
      if (def.type == Edm.boolean ? value != "true" && value != "false" : def.type == Edm.int32 && (digits.length == 0
          || digits.length > 10 || !digits.all!(c => c.isDigit)) || def.type == Edm.dateTimeOffset)
        throw EntitySetException.invalid("Property '" ~ name ~ "' has the wrong type");
      parts ~= name ~ " eq " ~ value;
    }
  }
  return parts.join(" and ");
}

///
unittest {
  import std.exception : assertThrown;

  auto m = translationModel();
  assert(filterOf(m.find("TranslationProjects"), ["status": "draft", "name": "O'Hara", "textCount": "3"])
      == "name eq 'O''Hara' and status eq 'draft' and textCount eq 3");
  assert(filterOf(m.find("TranslationProjects"), ["targetLanguages": "de"]) == "contains(targetLanguagesText,'de')");
  assertThrown!EntitySetException(filterOf(m.find("TranslationProjects"), ["colour": "red"]));
  assertThrown!EntitySetException(filterOf(m.find("TranslationProjects"), ["textCount": "3 or true"]));
}
