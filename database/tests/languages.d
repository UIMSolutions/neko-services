/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Languages: fallback, templates, and complete catalogs (tests/texts.py compares them with the texts in the code).
module tests.languages;

version (unittest):

import neko.services.database.presentation.i18n;
import std.algorithm : canFind;
import std.array : array;
import std.conv : to;

unittest {
    assert(translate("fr", "Tables") == "Tables" && translate("ja", "Tables") == "表" && translate("de", "Tables") == "Tabellen");
    assert(translate("fr", "Tenant {0} created", "acme") == "Tenant acme créé");
    // No translation, no such language: the English text
    assert(translate("fr", "A text nobody translated {0}", 1) == "A text nobody translated 1");
    assert(translate("xx", "Tables") == "Tables");
    // Messages of the core, with values inside and a message in a message
    assert(message("fr", "Table not found: orders") == "Table introuvable : orders");
    assert(message("de", "Row 7: Not a number: x") == "Zeile 7: Keine Zahl: x");
    assert(message("ja", "Row 7: Not a number: x") == "行 7: 数値ではありません: x");
    assert(message("en", "Table not found: orders") == "Table not found: orders");
}

unittest {
    auto fr = catalog("fr"), ja = catalog("ja"), de = catalog("de");
    assert(fr.length > 800 && fr.length == ja.length && fr.length == de.length);
    foreach (key, text; fr) {
        assert(key in ja && key in de, key);
        foreach (i; 0 .. 4) {
            auto p = "{" ~ i.to!string ~ "}";
            assert(key.canFind(p) == text.canFind(p) && key.canFind(p) == ja[key].canFind(p)
                && key.canFind(p) == de[key].canFind(p), key);
        }
    }
}
