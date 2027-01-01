/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The language of the current caller (one of supportedLanguages).
///
/// HTTP requests: withLanguage() negotiates the Accept-Language header (the
/// SAPUI5 OData V4 model sends the UI language) or the "sap-language" query
/// parameter and keeps the result per vibe.d task, so concurrent requests
/// never see each other's language. Outside of tasks (worker, tests) a
/// thread wide default applies (setDefaultLanguage).
module uim.platform.custom_domain.presentation.http.language;

import vibe.core.task : Task, TaskLocal;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse, HTTPServerRequestDelegate;
import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure.configuration;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

private TaskLocal!string taskLanguage;
private string threadLanguage = "en";

/// The language of the caller ("en", "de", "fr", …).
string currentLanguage() @trusted {
  if (Task.getThis() != Task.init) {
    auto l = taskLanguage.storage;
    if (l.length)
      return l;
  }
  return threadLanguage;
}

/// Set the language of the current task (or the thread default outside tasks).
void setCurrentLanguage(string language) @trusted {
  auto l = normalizeLanguage(language, threadLanguage);
  if (Task.getThis() != Task.init)
    taskLanguage = l;
  else
    threadLanguage = l;
}

/// The default outside of requests (worker) and of requests without a preference.
void setDefaultLanguage(string language) {
  threadLanguage = normalizeLanguage(language, "en");
}

/// HTTP middleware: language from "sap-language" or Accept-Language; answers
/// carry Content-Language.
HTTPServerRequestDelegate withLanguage(HTTPServerRequestDelegate handler, string defaultLanguage) {
  auto fallback = normalizeLanguage(defaultLanguage, "en");
  return (HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto explicit = req.query.get("sap-language", "");
    auto l = explicit.length ? normalizeLanguage(explicit, fallback) : normalizeLanguage(req.headers.get("Accept-Language",
      ""), fallback);
    taskLanguage = l;
    res.headers["Content-Language"] = l;
    handler(req, res);
  };
}

/// The message of an exception in the caller's language.
string localizedMessage(const Exception e) @trusted {
  if (auto f = cast(const CustomDomainException) e)
    return f.localized(currentLanguage);
  return translateText(e.msg, currentLanguage);
}

///
unittest {
  setDefaultLanguage("de-DE");
  assert(currentLanguage == "de");
  setDefaultLanguage("en");
  assert(localizedMessage(CustomDomainException.notFound("domain", "q9")) == "Custom domain 'q9' not found");
  setDefaultLanguage("de");
  assert(localizedMessage(CustomDomainException.notFound("certificate", "q9")) == "Zertifikat 'q9' wurde nicht gefunden");
  assert(localizedMessage(new Exception("Missing scope 'Write'")) == "Ihnen fehlt das Recht 'Write'");
  setDefaultLanguage("en");
  assert(localizedMessage(new Exception("Missing scope 'Write'")) == "Missing scope 'Write'");
}
