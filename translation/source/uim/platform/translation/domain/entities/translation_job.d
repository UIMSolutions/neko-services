/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// An asynchronous translation job: a text, a document or a whole project.
/// Jobs are processed by the background worker or on request.
module uim.platform.translation.domain.entities.translation_job;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// Documents of the document API are kept for so long.
enum long temporaryJobDays = 3;

struct TranslationJob {
  mixin TenantEntity!TranslationJobId;
  string name; /// "document en→de", "software Shop en→*"
  JobType jobType = JobType.document;
  TranslationProjectId projectId; /// software
  ProjectFileId fileId; /// software: only the texts of this file
  string sourceLanguage;
  string targetLanguage; /// software: "" = every target language of the project
  TranslationProvider provider = TranslationProvider.machineMt;
  string domainName;
  string contentType = "text/plain";
  string encoding; /// of both contents: "" = text, "base64" = binary
  string fileName; /// document
  bool temporary; /// deleted after temporaryJobDays
  string content;
  string translatedContent;
  long characterCount;
  int qualityScore;
  QualityLevel qualityLevel = QualityLevel.unknown;
  int glossaryHits;
  JobStatus status = JobStatus.pending;
  string statusMessage;
  int attempts;
  long startedAt;
  long completedAt;

  /// Waiting or running.
  bool isOpen() const {
    return status == JobStatus.pending || status == JobStatus.processing;
  }

  void validate() const {
    requireMaxLength(contentType, 100, "contentType");
    if (jobType == JobType.software) {
      if (projectId.isNull)
        throw TranslationException.invalid("error.required", "@term.project");
      requireLanguage(sourceLanguage, "sourceLanguage");
      return;
    }
    requireLanguagePair(sourceLanguage, targetLanguage);
    requireText(content, "content");
    if (encoding.length && encoding != "base64")
      throw TranslationException.invalid("error.invalidValue", "encoding", encoding, "base64");
    requireMaxLength(fileName, 500, "name");
    requireDomain(domainName);
  }
}
