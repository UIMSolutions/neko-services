/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Values of the translation projects and their texts.
module uim.platform.translation.domain.enumerations.projects;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// Where the source texts of a translation project come from.
enum ProjectType : string {
  file = "file", /// uploaded properties, XLIFF or JSON files
  git = "git", /// a Git repository (repositoryUrl, baseBranch)
  abap = "abap", /// an ABAP system (abapSystemId)
  api = "api" /// texts pushed through the API
}

/// Format of a software file.
enum FileType : string {
  properties = "properties", /// Java and SAPUI5
  json = "json",
  xliff = "xliff", /// version 1.2
  androidXml = "androidXml", /// string resources
  iosStrings = "iosStrings"
}

/// State of one translation in the process that its project demands.
enum TranslationState : string {
  untranslated = "untranslated",
  translated = "translated", /// no further step is demanded
  inPostEditing = "inPostEditing",
  inReview = "inReview",
  reviewed = "reviewed"
}

/// Lifecycle of a company MLTR.
enum MltrStatus : string {
  draft = "draft", /// new, or its files changed
  active = "active" /// can be used
}

/// Lifecycle of a translation project.
enum ProjectStatus : string {
  draft = "draft", /// being set up, not translated yet
  active = "active", /// ready for translation
  inProgress = "inProgress", /// some texts are not translated into every target language
  completed = "completed", /// every text is translated into every target language
  archived = "archived" /// read-only
}

/// State of a text across the target languages of its project.
enum TextStatus : string {
  untranslated = "untranslated", /// no target language translated
  partial = "partial", /// some target languages translated
  translated = "translated", /// every target language translated
  reviewed = "reviewed" /// every target language translated and reviewed
}

/// What kind of software text is translated (recommended length, style).
enum TextType : string {
  uiText = "uiText", /// button labels, menu items, field labels
  tooltip = "tooltip",
  errorMessage = "errorMessage",
  documentation = "documentation",
  notification = "notification",
  emailBody = "emailBody",
  reportTitle = "reportTitle",
  log = "log"
}
