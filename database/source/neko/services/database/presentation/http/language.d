/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Language of the running request.
module neko.services.database.presentation.http.language;

import neko.services.database.presentation.i18n : chooseLanguage, message;
import vibe.core.task : TaskLocal;
import vibe.http.server : HTTPServerRequest;

@safe:

enum languageCookie = "hdb_language";

private TaskLocal!string requestLanguage;

string currentLanguage() {
    string l = requestLanguage;
    return l.length ? l : "en";
}

/// One connection serves several requests in the same task, so the gate calls this for each of them.
void bindLanguage(HTTPServerRequest req, string fallback) {
    requestLanguage = chooseLanguage(req.cookies.get(languageCookie, ""), req.headers.get("Accept-Language", ""), fallback);
}

/// A message of the core in the language of the request.
string localized(string text) {
    return message(currentLanguage, text);
}
