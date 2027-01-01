/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// A source text of a translation project, identified by its key, with one
/// translation per target language.
module uim.platform.translation.domain.entities.project_text;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

enum size_t maxSourceTextLength = 5000;

struct ProjectText {
  mixin TenantEntity!ProjectTextId;
  TranslationProjectId projectId;
  ProjectFileId fileId; /// the file it comes from, if any
  string name; /// text key, unique in the project, e.g. "BUTTON_SAVE"
  string sourceText;
  TextType textType = TextType.uiText;
  string textTypeCode; /// of SAP as named in the file, e.g. "XBUT"
  long maxLength; /// 0 = unlimited
  string context; /// hint for translators
  TextTranslation[] translations;
  TextStatus status = TextStatus.untranslated;

  void validate() const {
    if (projectId.isNull)
      throw TranslationException.invalid("error.required", "@term.project");
    if (fileId.isNull)
      requireTextKey(name);
    else { // the file decides about its keys
      requireText(name, "textKey");
      requireMaxLength(name, 200, "textKey");
    }
    requireText(sourceText, "sourceText");
    requireMaxLength(sourceText, maxSourceTextLength, "sourceText");
    requireMaxLength(context, 2000, "context");
    requireRange(maxLength, 0, 1_000_000, "maxLength");
    foreach (t; translations)
      requireLanguage(t.language, "targetLanguage");
  }
}

///
unittest {
  ProjectText t;
  t.projectId = TranslationProjectId("p");
  t.name = "BUTTON_SAVE";
  t.sourceText = "Save";
  t.validate();
  t.name = "BUTTON SAVE";
  assert(failsWith(TranslationErrorKind.invalid, () { t.validate(); }));
}
