/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Requests of the translation without storing anything.
module uim.platform.translation.application.dtos.requests;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// Software or UI texts.
struct TranslateTextsRequest {
  TenantId tenantId;
  Caller caller;
  string sourceLanguage;
  string targetLanguage;
  string[] texts;
  string provider; /// "" = configured default
  string domainName;
  string textType; /// "" = uiText
}

/// The text content of a document.
struct TranslateDocumentRequest {
  TenantId tenantId;
  Caller caller;
  string sourceLanguage;
  string targetLanguage;
  string content;
  string contentType = "text/plain";
  string provider;
  string domainName;
  string encoding; /// of the content: "" or "base64"
  long maxCharacters; /// 0 = limit of the service
}
