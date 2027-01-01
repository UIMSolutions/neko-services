/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// State rules of projects, texts and jobs.
module uim.platform.translation.domain.services.lifecycle;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// Status of a text across the target languages of its project.
TextStatus textStatusOf(const TextTranslation[] translations, const string[] targetLanguages) pure {
  size_t done, reviewed;
  foreach (lang; targetLanguages) {
    auto t = translationFor(translations, lang);
    if (t.text.length == 0)
      continue;
    done++;
    if (t.reviewed)
      reviewed++;
  }
  if (done == 0)
    return TextStatus.untranslated;
  if (done < targetLanguages.length)
    return TextStatus.partial;
  return reviewed == done ? TextStatus.reviewed : TextStatus.translated;
}

/// Where a translation is in the process of its project.
TranslationState translationStateOf(const TranslationProject p, const TextTranslation t) pure {
  if (t.text.length == 0)
    return TranslationState.untranslated;
  if (t.reviewed)
    return TranslationState.reviewed;
  if (p.postEditingRequired && !t.postEdited)
    return TranslationState.inPostEditing;
  return p.reviewRequired || p.postEditingRequired ? TranslationState.inReview : TranslationState.translated;
}

/// Translated (text, target language) pairs in percent.
int completionOf(const ProjectText[] texts, const string[] targetLanguages) pure {
  auto total = texts.length * targetLanguages.length;
  if (total == 0)
    return 0;
  size_t done;
  foreach (ref text; texts)
    foreach (lang; targetLanguages)
      if (translationFor(text.translations, lang).text.length > 0)
        done++;
  return cast(int)(done * 100 / total);
}

/// Project status after its progress changed; draft and archived projects keep theirs.
ProjectStatus progressStatus(ProjectStatus current, int completionPercent, long textCount) pure {
  if (current == ProjectStatus.archived || current == ProjectStatus.draft)
    return current;
  if (textCount > 0 && completionPercent >= 100)
    return ProjectStatus.completed;
  return completionPercent > 0 ? ProjectStatus.inProgress : ProjectStatus.active;
}

/// Throw conflict unless the status is one of the allowed ones.
void requireStatus(S)(string term, string name, S status, const S[] allowed...) {
  if (!allowed.canFind(status))
    throw TranslationException.conflict("rule.wrongState", "@term." ~ term, name, "@enum." ~ cast(string) status);
}

///
unittest {
  auto langs = ["de", "fr"];
  assert(textStatusOf([], langs) == TextStatus.untranslated && textStatusOf([], []) == TextStatus.untranslated);
  assert(textStatusOf([TextTranslation("de", "x")], langs) == TextStatus.partial);
  auto both = [TextTranslation("de", "x"), TextTranslation("fr", "y")];
  assert(textStatusOf(both, langs) == TextStatus.translated);
  both[0].reviewed = both[1].reviewed = true;
  assert(textStatusOf(both, langs) == TextStatus.reviewed);

  ProjectText a, b;
  a.translations = both;
  assert(completionOf([a, b], langs) == 50);
  assert(progressStatus(ProjectStatus.active, 50, 2) == ProjectStatus.inProgress);
  assert(progressStatus(ProjectStatus.inProgress, 100, 2) == ProjectStatus.completed);
  assert(progressStatus(ProjectStatus.completed, 0, 0) == ProjectStatus.active);
  assert(progressStatus(ProjectStatus.draft, 100, 2) == ProjectStatus.draft);
  TranslationProject p;
  auto t = TextTranslation("de", "x");
  assert(translationStateOf(p, t) == TranslationState.translated && translationStateOf(p, TextTranslation.init) == TranslationState.untranslated);
  p.reviewRequired = true;
  assert(translationStateOf(p, t) == TranslationState.inReview);
  p.postEditingRequired = true;
  assert(translationStateOf(p, t) == TranslationState.inPostEditing);
  t.postEdited = true;
  assert(translationStateOf(p, t) == TranslationState.inReview);
  t.reviewed = true;
  assert(translationStateOf(p, t) == TranslationState.reviewed);
  assert(failsWith(TranslationErrorKind.conflict, () {
      requireStatus("job", "x", JobStatus.completed, JobStatus.pending);
    }));
}
