/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The files of projects of the type file: upload, translate in the background, download.
module uim.platform.translation.application.usecases.project_files;

import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

class ManageProjectFilesUseCase : TranslationInteractor, IManageProjectFiles {
  protected IManageProjects projects;
  protected IManageJobs jobs;
  protected ProjectTranslationService service;

  this(TranslationRepositories repos, IClock clock, IAuditTrail audit, ITranslationUnitOfWork unitOfWork, TranslationPolicy policy,
    IManageProjects projects, IManageJobs jobs, ProjectTranslationService service) {
    super(repos, clock, audit, unitOfWork, policy);
    this.projects = projects;
    this.jobs = jobs;
    this.service = service;
  }

  /// The project, if it has files.
  private TranslationProject projectOf(TenantId t, TranslationProjectId id, const Caller caller) {
    auto p = projects.resolve(t, id.value, caller);
    if (p.projectType != ProjectType.file)
      throw TranslationException.ruleViolation("rule.notFileProject", p.name);
    return p;
  }

  /// … and may change it now.
  private TranslationProject changeable(TenantId t, TranslationProjectId id, const Caller caller) {
    caller.require(writeScope);
    auto p = projectOf(t, id, caller);
    p.requireWritable();
    auto open = repos.jobs.findByProject(t, p.id).filter!(j => j.isOpen);
    if (!open.empty)
      throw TranslationException.conflict("rule.projectOpenJobs", p.name, open.front.name);
    return p;
  }

  private ProjectFile fileOf(const TranslationProject p, ProjectFileId id) {
    auto f = repos.files.findById(p.tenantId, id);
    if (f.isNull || f.projectId != p.id)
      throw TranslationException.notFound("file", id.value);
    return f;
  }

  ProjectFile[] list(TenantId t, TranslationProjectId project, const Caller caller) {
    return repos.files.findByProject(t, projects.resolve(t, project.value, caller).id);
  }

  ProjectFile upload(UploadFile u) {
    auto t = u.tenantId;
    auto p = changeable(t, TranslationProjectId(u.projectId), u.caller);
    auto type = fileTypeOfName(u.name);
    if (p.fileType.length && type != p.fileType)
      throw TranslationException.invalid("error.fileFormat", u.name);
    auto same = repos.files.findByProject(t, p.id).find!(f => f.name == u.name);
    ProjectFile f;
    if (same.length)
      f = same[0];
    else {
      stampCreated!(ProjectFile, ProjectFileId)(f, t, u.caller.user, nextNumber(repos.files.findAll(t).map!(x => x.id.value).array), nextTime);
      f.projectId = p.id;
      f.name = u.name;
    }
    f.fileType = type;
    f.targetPattern = u.targetPattern.strip;
    f.content = contentOf(u.data, type, u.name);
    f.validate();
    auto segments = segmentsOfFile(type, f.content).segments;
    f.textCount = segments.length;
    stampUpdated(f, u.caller.user, now);

    ProjectText[string] former;
    if (same.length)
      foreach (x; repos.texts.findByProject(t, p.id))
        if (x.fileId == f.id)
          former[x.name] = x;
    auto limit = tenantQuotaOf(t).texts;
    if (limit > 0 && repos.texts.countAll(t) - former.length + segments.length > limit)
      throw TranslationException.ruleViolation("rule.quotaTexts", t.value, limit.to!string);

    ProjectText[] texts;
    foreach (s; segments) {
      ProjectText x;
      if (auto old = s.key in former) {
        x = *old;
        former.remove(s.key);
      } else
        stampCreated!(ProjectText, ProjectTextId)(x, t, u.caller.user, newResourceId, nextTime);
      if (x.sourceText != s.text)
        x.translations = null; // outdated
      x.projectId = p.id;
      x.fileId = f.id;
      x.name = s.key;
      x.sourceText = s.text;
      x.textTypeCode = s.textType;
      x.textType = textTypeOfCode(s.textType);
      x.maxLength = s.maxLength;
      x.context = s.note;
      x.status = textStatusOf(x.translations, p.targetLanguages);
      stampUpdated(x, u.caller.user, now);
      x.validate();
      texts ~= x;
    }
    batch(() {
      repos.files.save(f);
      foreach (x; texts)
        repos.texts.save(x);
      foreach (gone; former.byValue)
        repos.texts.removeById(t, gone.id);
      service.refresh(t, p.id);
    });
    emit("project.fileUploaded", t, u.caller.user, p.id.value, ["name": p.name, "file": f.name, "texts": f.textCount.to!string]);
    return f;
  }

  /// .properties files may be in ISO 8859-1.
  private static string contentOf(immutable(ubyte)[] data, FileType type, string name) {
    try
      return textOfBytes(data, name);
    catch (TranslationException e) {
      if (type != FileType.properties)
        throw e;
      return data.map!(b => cast(dchar) b).to!string;
    }
  }

  void remove(TenantId t, TranslationProjectId project, ProjectFileId file, const Caller caller) {
    auto p = changeable(t, project, caller);
    auto f = fileOf(p, file);
    batch(() {
      foreach (x; repos.texts.findByProject(t, p.id))
        if (x.fileId == f.id)
          repos.texts.removeById(t, x.id);
      repos.files.removeById(t, f.id);
      service.refresh(t, p.id);
    });
    emit("project.fileRemoved", t, caller.user, p.id.value, ["name": p.name, "file": f.name]);
  }

  TranslationJob execute(TenantId t, TranslationProjectId project, ProjectFileId file, const Caller caller) {
    auto p = changeable(t, project, caller);
    if (!file.isNull)
      fileOf(p, file);
    else if (repos.files.findByProject(t, p.id).length == 0)
      throw TranslationException.conflict("rule.noFiles", p.name);
    JobInput i;
    i.jobType = JobType.software;
    i.projectId = p.id.value;
    i.fileId = file.value;
    return jobs.create(createCommand(t, Caller(caller.user, caller.scopes.dup, caller.trusted), "", i));
  }

  immutable(ubyte)[] download(TenantId t, TranslationProjectId project, ProjectFileId file, const string[] languages, const Caller caller) {
    caller.require(readScope);
    auto p = projectOf(t, project, caller);
    auto files = file.isNull ? repos.files.findByProject(t, p.id) : [fileOf(p, file)];
    if (files.length == 0)
      throw TranslationException.conflict("rule.noFiles", p.name);
    foreach (l; languages)
      p.requireTarget(l);
    ProjectText[string][string] texts; // file → key → text
    bool any;
    foreach (x; repos.texts.findByProject(t, p.id)) {
      texts[x.fileId.value][x.name] = x;
      any = any || x.translations.length > 0;
    }
    if (!any)
      throw TranslationException.conflict("rule.notTranslated", p.name);
    NamedContent[] results;
    bool[string] names;
    foreach (f; files) {
      auto own = texts.get(f.id.value, null);
      foreach (language; languages.length ? languages : p.targetLanguages) {
        auto content = segmentsOfFile(f.fileType, f.content, language, p.escapeNonAscii).render((const TextSegment s) {
          auto x = s.key in own;
          auto translation = x is null ? "" : translationFor(x.translations, language).text;
          return translation.length ? translation : s.text; // what is missing stays in the source language
        });
        auto name = f.targetPath(language);
        if (name in names) // patterns of two files may lead to the same place
          throw TranslationException.conflict("error.filePath", name);
        names[name] = true;
        results ~= NamedContent(name, content);
      }
    }
    emit("project.downloaded", t, caller.user, p.id.value, ["name": p.name, "files": results.length.to!string]);
    return zipOf(results);
  }
}
