/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Company MLTRs: create, add XLIFF files, activate, use.
module uim.platform.translation.application.usecases.company_mltrs;

import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

class ManageCompanyMltrsUseCase : ResourceInteractor!(CompanyMltr, CompanyMltrId, CompanyMltrInput), IManageCompanyMltrs {
  this(TranslationRepositories repos, IClock clock, IAuditTrail audit, ITranslationUnitOfWork unitOfWork, TranslationPolicy policy) {
    super(repos, clock, audit, unitOfWork, policy);
  }

  protected override IEntityRepository!(CompanyMltr, CompanyMltrId) store() {
    return repos.mltrs;
  }

  protected override string term() {
    return "mltr";
  }

  protected override string eventPrefix() {
    return "mltr";
  }

  protected override string requiredScope() {
    return writeScope;
  }

  protected override CompanyMltrInput toInput(const CompanyMltr e) {
    return CompanyMltrInput(e.name, e.description);
  }

  protected override void fromInput(TenantId t, ref CompanyMltr e, CompanyMltrInput i, bool creating, const Caller caller) {
    e.name = i.name.strip;
    e.description = i.description.strip;
  }

  protected override void beforeSave(TenantId t, ref CompanyMltr e, bool creating, const string[] changed, const Caller caller) {
    if (repos.mltrs.findAll(t).any!(x => x.id != e.id && x.name == e.name))
      throw TranslationException.exists("mltr", e.name);
  }

  /// Ids are numbers, like those of SAP.
  override CompanyMltr create(CreateCommand!CompanyMltrInput c) {
    if (c.id.strip.length == 0)
      c.id = nextNumber(repos.mltrs.findAll(c.tenantId).map!(m => m.id.value).array);
    return super.create(c);
  }

  protected override AuditData beforeRemove(TenantId t, const CompanyMltr e, const Caller caller) {
    foreach (p; repos.projects.findAll(t))
      if (p.companyMltrId == e.id.value)
        throw TranslationException.conflict("rule.mltrInUse", e.name, p.name);
    auto files = repos.mltrFiles.findByMltr(t, e.id);
    foreach (f; files)
      repos.mltrFiles.removeById(t, f.id);
    return ["files": files.length.to!string];
  }

  // ── files ──────────────────────────────────────────────────────────────

  MltrFile[] files(TenantId t, CompanyMltrId id, const Caller caller) {
    get(t, id, caller);
    return repos.mltrFiles.findByMltr(t, id);
  }

  MltrFile[] addFile(TenantId t, CompanyMltrId id, string name, string description, string content, const Caller caller) {
    caller.require(writeScope);
    auto mltr = get(t, id, caller);
    MltrFile[] added;
    foreach (x; readXliff(content)) {
      MltrFile f;
      stampCreated!(MltrFile, MltrFileId)(f, t, caller.user, newResourceId, nextTime);
      f.mltrId = id;
      f.name = name.strip;
      f.description = description.strip.length ? description.strip : x.description;
      f.sourceLanguage = x.sourceLanguage;
      f.targetLanguage = x.targetLanguage;
      f.domainName = x.domainName;
      f.objectName = x.objectName;
      f.units = x.units;
      f.validate();
      requireConsistent([f]);
      added ~= f;
    }
    batch(() {
      foreach (old; repos.mltrFiles.findByMltr(t, id).filter!(o => o.name == name.strip))
        repos.mltrFiles.removeById(t, old.id);
      foreach (f; added)
        repos.mltrFiles.save(f);
      deactivate(mltr, caller);
    });
    emit("mltr.fileAdded", t, caller.user, id.value, ["name": mltr.name, "file": name]);
    return added;
  }

  void removeFile(TenantId t, CompanyMltrId id, MltrFileId file, const Caller caller) {
    caller.require(writeScope);
    auto mltr = get(t, id, caller);
    auto f = repos.mltrFiles.findById(t, file);
    if (f.isNull || f.mltrId != id)
      throw TranslationException.notFound("file", file.value);
    batch(() { repos.mltrFiles.removeById(t, file); deactivate(mltr, caller); });
    emit("mltr.fileRemoved", t, caller.user, id.value, ["name": mltr.name, "file": f.name]);
  }

  private void deactivate(CompanyMltr mltr, const Caller caller) {
    mltr.status = MltrStatus.draft;
    stampUpdated(mltr, caller.user, now);
    repos.mltrs.save(mltr);
  }

  CompanyMltr activate(TenantId t, CompanyMltrId id, const Caller caller) {
    caller.require(writeScope);
    auto mltr = get(t, id, caller);
    auto all = repos.mltrFiles.findByMltr(t, id);
    if (all.length == 0)
      throw TranslationException.ruleViolation("rule.mltrEmpty", mltr.name);
    requireConsistent(all);
    mltr.status = MltrStatus.active;
    mltr.sourceLanguage = all[0].sourceLanguage;
    mltr.targetLanguages = all.map!(f => f.targetLanguage).array.sort.uniq.array;
    mltr.unitCount = all.map!(f => f.units.length).sum;
    mltr.activatedAt = now;
    stampUpdated(mltr, caller.user, now);
    repos.mltrs.save(mltr);
    emit("mltr.activated", t, caller.user, id.value, auditData(mltr));
    return mltr;
  }
}
