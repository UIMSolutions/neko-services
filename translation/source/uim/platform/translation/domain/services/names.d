/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Naming rules of text keys, repositories and jobs.
module uim.platform.translation.domain.services.names;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

enum size_t maxTextKeyLength = 120;

/// A text key: letters, digits, '_', '.' and '-' ("BUTTON_SAVE", "app.title").
bool isTextKey(string key) pure {
  import std.ascii : isAlphaNum;

  return key.length > 0 && key.length <= maxTextKeyLength && key.all!(c => c < 128 && (isAlphaNum(c) || c == '_' || c == '.' || c == '-'));
}

void requireTextKey(string key) {
  requireText(key, "textKey");
  if (!isTextKey(key))
    throw TranslationException.invalid("error.textKey", key, maxTextKeyLength.to!string);
}

/// An http(s), git or ssh URL of a Git repository.
bool isRepositoryUrl(string url) pure {
  return (url.startsWith("https://") && url.length > 8) || (url.startsWith("http://") && url.length > 7)
    || (url.startsWith("git@") && url.canFind(":")) || (url.startsWith("ssh://") && url.length > 6);
}

/// "document en→de", "software Shop en→*".
string jobName(JobType type, string sourceLanguage, string targetLanguage, string projectName = "") pure {
  return cast(string) type ~ (projectName.length ? " " ~ projectName : "") ~ " " ~ sourceLanguage ~ "→"
    ~ (targetLanguage.length ? targetLanguage : "*");
}

///
unittest {
  assert(isTextKey("BUTTON_SAVE") && isTextKey("app.title-1") && !isTextKey("BUTTON SAVE") && !isTextKey("") && !isTextKey("ä"));
  assert(isRepositoryUrl("https://github.com/acme/app.git") && isRepositoryUrl("git@github.com:acme/app.git"));
  assert(!isRepositoryUrl("ftp://x") && !isRepositoryUrl(""));
  assert(jobName(JobType.software, "en", "", "Shop") == "software Shop en→*");
}
