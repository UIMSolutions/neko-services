/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Translation of project texts, and the progress of the projects.
module uim.platform.translation.application.services.project_translation;

import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

class ProjectTranslationService {
  protected TranslationRepositories repos;
  protected Translator translator;
  protected IClock clock;
  protected ITranslationUnitOfWork unitOfWork;
  private size_t deferred; /// depth of bulk()
  private bool[TranslationProjectId][TenantId] changed; /// projects to refresh after bulk()

  /// Outcome of translating texts of a project.
  struct Run {
    size_t texts; /// examined
    size_t translations; /// created or replaced
    int glossaryHits;
    int[] scores;
    long characters;
  }

  this(TranslationRepositories repos, Translator translator, IClock clock, ITranslationUnitOfWork unitOfWork) {
    this.repos = repos;
    this.translator = translator;
    this.clock = clock;
    this.unitOfWork = unitOfWork;
  }

  /// Translate texts of a project into languages and store the changed ones.
  /// Missing translations are created, existing ones replaced with force, and
  /// reviewed ones never replaced.
  Run translate(const TranslationProject project, ProjectText[] texts, const string[] languages, bool force, UserId actor) {
    translator.requireAvailable(project.provider);
    Run run;
    ProjectText[] done;
    GlossaryEntry[][string] terms;
    foreach (lang; languages)
      terms[lang] = translator.termsFor(project.tenantId, project.sourceLanguage, lang, project.domainName, project.provider);
    auto memory = project.companyMltrId.length ? new CompanyMemory(repos, project.tenantId, CompanyMltrId(project.companyMltrId),
      project.sourceLanguage) : null;
    auto now = clock.now;
    foreach (text; texts) {
      run.texts++;
      auto before = run.translations;
      foreach (lang; languages) {
        auto existing = translationFor(text.translations, lang);
        if (existing.reviewed || (existing.text.length > 0 && !force))
          continue;
        auto known = memory is null ? MemoryHit.init : memory.find(text.sourceText, lang, project.domainName, text.textTypeCode);
        if (known.text.length) {
          auto tooLong = text.maxLength > 0 && known.text.walkLength > text.maxLength;
          auto quality = tooLong ? truncatedQuality : companyMltrQuality;
          text.translations = withTranslation(text.translations, TextTranslation(lang, tooLong ? known.text.to!dstring[0 .. text.maxLength]
              .to!string : known.text, TranslationProvider.companyMltr, quality, 0, false, now));
          run.translations++;
          run.scores ~= quality;
          run.characters += text.sourceText.walkLength;
          continue;
        }
        auto r = translator.translate(text.sourceText, project.sourceLanguage, lang, project.provider, project.domainName,
          text.textType, text.maxLength, terms[lang]);
        text.translations = withTranslation(text.translations, TextTranslation(lang, r.translatedText, project.provider,
            r.qualityScore, r.glossaryHits, false, now));
        run.translations++;
        run.glossaryHits += r.glossaryHits;
        run.scores ~= r.qualityScore;
        run.characters += text.sourceText.walkLength;
      }
      if (run.translations > before) {
        text.status = textStatusOf(text.translations, project.targetLanguages);
        stampUpdated(text, actor, now);
        done ~= text;
      }
    }
    unitOfWork.batch(() {
      foreach (text; done)
        repos.texts.save(text);
      if (done.length) {
        auto p = repos.projects.findById(project.tenantId, project.id);
        p.lastTranslatedAt = now;
        repos.projects.save(p);
      }
      refresh(project.tenantId, project.id);
    });
    return run;
  }

  /// Recompute text count, completion and status of a project from its texts.
  void refresh(TenantId t, TranslationProjectId id) {
    if (deferred) {
      changed[t][id] = true;
      return;
    }
    auto project = repos.projects.findById(t, id);
    if (project.isNull)
      return;
    auto before = project;
    auto texts = repos.texts.findByProject(t, id);
    project.textCount = texts.length;
    project.completionPercent = completionOf(texts, project.targetLanguages);
    project.status = progressStatus(project.status, project.completionPercent, project.textCount);
    if (project != before)
      repos.projects.save(project);
  }

  /// The target languages changed: the status of every text may, too.
  void restatus(const TranslationProject project) {
    foreach (text; repos.texts.findByProject(project.tenantId, project.id)) {
      auto status = textStatusOf(text.translations, project.targetLanguages);
      if (status == text.status)
        continue;
      text.status = status;
      repos.texts.save(text);
    }
  }

  /// Refresh the projects that work changes once, at the end.
  void bulk(scope void delegate() @safe work) {
    deferred++;
    scope (exit) {
      if (--deferred == 0) {
        auto wanted = changed;
        changed = null;
        foreach (t, ids; wanted)
          foreach (id; ids.byKey)
            refresh(t, id);
      }
    }
    work();
  }
}
