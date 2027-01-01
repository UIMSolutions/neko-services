/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The translation from the glossary to the finished project, through the
/// composition root.
module tests.translations;

import uim.platform.translation;

@safe:

version (unittest) {
  private enum t = TenantId("default");

  private Caller jane() {
    return Caller.withScopes("jane", [readScope, writeScope]);
  }

  private TranslationContainer container() {
    auto c = new TranslationContainer(loadTranslationConfig(["storage": Json("memory"), "maxBatchSize": Json(3)], "/nonexistent"));
    c.audit.log = false;
    return c;
  }

  private bool fails(TranslationErrorKind kind, scope void delegate() @safe dg) {
    return failsWith(kind, dg);
  }

  private alias Kind = TranslationErrorKind;

  private GlossaryEntryInput term(string source, string target, bool mandatory, string to = "de") {
    return GlossaryEntryInput("EN", to, source, target, "", "", mandatory);
  }
}

/// Glossary and translation without storing anything.
unittest {
  auto c = container();
  auto p = c.ports;
  auto invoice = p.glossary.create(createCommand(t, jane, "", term("invoice", "Faktura", true)));
  assert(invoice.name == "invoice (en→de)");
  assert(fails(Kind.conflict, () { p.glossary.create(createCommand(t, jane, "", term("Invoice", "Rechnung", true))); }));
  assert(fails(Kind.invalid, () { p.glossary.create(createCommand(t, jane, "", term("x", "y", true, "en"))); }));
  p.glossary.create(createCommand(t, jane, "", term("customer", "Debitor", false)));

  auto r = TranslateTextsRequest(t, jane, "en", "de", ["Save", "Open invoice", "Delete customer"]);
  auto result = p.translate.translateTexts(r);
  assert(result.count == 3 && result.provider == TranslationProvider.machineMt);
  assert(result.translations[0].translatedText == "Speichern");
  assert(result.translations[1].translatedText.canFind("Faktura") && result.translations[1].glossaryHits == 1);
  assert(!result.translations[2].translatedText.canFind("Debitor"), "optional entries are for companyMltr");
  r.provider = "companyMltr";
  assert(p.translate.translateTexts(r).translations[2].translatedText.canFind("Debitor"));
  r.texts ~= "one too many";
  assert(fails(Kind.invalid, () { p.translate.translateTexts(r); }));
  r.texts = ["x"];
  r.provider = "babelfish";
  assert(fails(Kind.invalid, () { p.translate.translateTexts(r); }));
  r.provider = "";
  r.caller = Caller.withScopes("vic", [readScope]);
  assert(fails(Kind.forbidden, () { p.translate.translateTexts(r); }));

  auto d = TranslateDocumentRequest(t, jane, "en", "de", `{"title": "Invoice", "count": 3, "items": ["Save", "Cancel"]}`, "application/json");
  auto j = parseJsonString(p.translate.translateDocument(d).translatedContent);
  assert(j["title"].get!string == "Faktura" && j["count"].get!long == 3 && j["items"][1].get!string == "Abbrechen");
  d.content = "[".replicate(5000) ~ "]".replicate(5000);
  assert(fails(Kind.invalid, () { p.translate.translateDocument(d); }), "nested too deeply");
  d.contentType = "text/x-java-properties";
  d.content = "# comment\nbutton.save=Save\nbutton.cancel=Cancel";
  assert(p.translate.translateDocument(d).translatedContent == "# comment\nbutton.save=Speichern\nbutton.cancel=Abbrechen");
}

/// Project, texts, review, jobs, archive.
unittest {
  auto c = container();
  auto p = c.ports;
  p.glossary.create(createCommand(t, jane, "", term("invoice", "Faktura", true)));
  ProjectInput i;
  i.name = "Webshop";
  i.targetLanguages = ["de", "fr", "xx"];
  assert(fails(Kind.invalid, () { p.projects.create(createCommand(t, jane, "", i)); }), "unsupported language");
  i.targetLanguages = ["de", "FR"];
  i.projectType = "git";
  assert(fails(Kind.invalid, () { p.projects.create(createCommand(t, jane, "", i)); }), "repository missing");
  i.repositoryUrl = "https://github.com/acme/webshop.git";
  auto project = p.projects.create(createCommand(t, jane, "", i));
  auto pid = project.id;
  assert(project.status == ProjectStatus.draft && project.targetLanguages == ["de", "fr"] && project.baseBranch == "main");
  assert(fails(Kind.conflict, () { p.projects.create(createCommand(t, jane, "", i)); }), "name taken");

  ProjectText add(string key, string source, string type = "uiText") {
    return p.texts.create(createCommand(t, jane, "", ProjectTextInput(pid.value, key, source, type)));
  }

  assert(fails(Kind.invalid, () { add("BUTTON SAVE", "Save"); }));
  auto save = add("BUTTON_SAVE", "Save");
  assert(fails(Kind.conflict, () { add("BUTTON_SAVE", "Save"); }));
  auto message = add("MSG_INVOICE", "Invoice not found", "errorMessage");
  assert(p.projects.get(t, pid, jane).textCount == 2);

  p.projects.activate(t, pid, jane);
  assert(fails(Kind.conflict, () { p.projects.activate(t, pid, jane); }));
  project = p.projects.translate(t, pid, false, jane);
  assert(project.status == ProjectStatus.completed && project.completionPercent == 100);
  string translation(ProjectTextId id, string language) {
    return translationFor(p.texts.get(t, id, jane).translations, language).text;
  }

  assert(translation(save.id, "de") == "Speichern" && translation(save.id, "fr") == "Enregistrer");
  assert(translation(message.id, "de") == "Faktura nicht gefunden");

  // by a person: reviewed, and kept by the machine
  p.texts.setTranslation(t, save.id, "de", "Sichern", jane);
  assert(fails(Kind.ruleViolation, () { p.texts.setTranslation(t, save.id, "es", "Guardar", jane); }));
  assert(p.texts.review(t, save.id, "fr", jane).status == TextStatus.reviewed);
  assert(fails(Kind.conflict, () { p.texts.review(t, save.id, "", jane); }));
  p.projects.translate(t, pid, true, jane);
  assert(translation(save.id, "de") == "Sichern");

  // another language: in progress again
  i.targetLanguages = ["de", "fr", "es"];
  project = p.projects.update(updateCommand(t, jane, pid.value, i, "targetLanguages"));
  assert(project.status == ProjectStatus.inProgress && project.completionPercent == 66);
  i.sourceLanguage = "nl";
  assert(fails(Kind.conflict, () { p.projects.update(updateCommand(t, jane, pid.value, i, "sourceLanguage")); }));

  // a new source text discards its translations
  auto changed = p.texts.update(updateCommand(t, jane, message.id.value, ProjectTextInput("", "", "Invoice is required"), "sourceText"));
  assert(changed.status == TextStatus.untranslated);
  p.texts.translate(t, message.id, jane);
  assert(translation(message.id, "es").canFind("obligatorio"));

  // ── jobs
  JobInput j;
  j.sourceLanguage = "en";
  j.targetLanguage = "fr";
  assert(fails(Kind.invalid, () { p.jobs.create(createCommand(t, jane, "", j)); }), "no content");
  j.content = "Welcome\nPlease enter your password";
  auto job = p.jobs.create(createCommand(t, jane, "", j));
  assert(job.status == JobStatus.pending);
  assert(fails(Kind.conflict, () { p.jobs.update(updateCommand(t, jane, job.id.value, j, "content")); }));
  JobInput s;
  s.jobType = "software";
  s.projectId = "Webshop"; // by name
  s.targetLanguage = "es";
  p.jobs.create(createCommand(t, jane, "", s));
  assert(fails(Kind.conflict, () { p.projects.remove(t, pid, jane); }), "open job");

  auto report = p.jobs.processPending(t, 0, jane);
  assert(report.processed == 2 && report.completed == 2, report.messages.join("; "));
  job = p.jobs.get(t, job.id, jane);
  assert(job.status == JobStatus.completed && job.translatedContent == "Bienvenue\nVeuillez saisir vos mot de passe");
  assert(job.qualityLevel != QualityLevel.unknown && p.projects.get(t, pid, jane).status == ProjectStatus.completed);
  assert(fails(Kind.conflict, () { p.jobs.process(t, job.id, jane); }));
  assert(fails(Kind.conflict, () { p.jobs.cancel(t, job.id, jane); }));
  auto third = p.jobs.create(createCommand(t, jane, "", j)).id;
  p.jobs.cancel(t, third, jane);
  p.jobs.retry(t, third, jane);
  new JobWorker(p.jobs, () => [t.value]).tick();
  assert(p.jobs.get(t, third, jane).status == JobStatus.completed);

  // ── archived projects are read-only
  p.projects.archive(t, pid, jane);
  assert(fails(Kind.conflict, () { p.texts.translate(t, save.id, jane); }));
  assert(fails(Kind.conflict, () { p.jobs.create(createCommand(t, jane, "", s)); }));
  p.projects.reopen(t, pid, jane);

  auto stats = p.statistics.compute(t);
  assert(stats.projects == 1 && stats.texts == 2 && stats.translations == 6 && stats.glossaryMandatory == 1);
  assert(stats.jobs == 3 && stats.jobsCompleted == 3 && stats.averageQuality > 0 && stats.targetLanguages == ["de", "es", "fr"]);
  p.projects.remove(t, pid, jane);
  assert(p.texts.list(t, jane).length == 0, "the texts go with the project");
}

/// A provider that is switched off, and a job that was interrupted.
unittest {
  auto c = new TranslationContainer(loadTranslationConfig(["storage": Json("memory"), "providers": Json("mltr,machineMt")], "/nonexistent"));
  c.audit.log = false;
  auto r = TranslateTextsRequest(t, jane, "en", "de", ["Save"], "llm");
  assert(failsWith(TranslationErrorKind.ruleViolation, () { c.ports.translate.translateTexts(r); }));
  assert(c.ports.catalog.providers.count!(p => p.available) == 2);

  auto job = c.ports.jobs.create(createCommand(t, jane, "", JobInput("text", "", "en", "de", "", "", "text/plain", "Save")));
  job.status = JobStatus.processing;
  job.startedAt = nowStdTime - 2 * staleJobSeconds * 10_000_000;
  c.repositories.jobs.save(job);
  assert(c.ports.jobs.processPending(t, 0, jane).completed == 1);
}

/// All languages of NATO members and Japanese can be translated and shown.
unittest {
  foreach (language; ["bg", "cnr", "cs", "da", "de", "el", "en", "es", "et", "fi", "fr", "hr", "hu", "is", "it", "ja", "lb", "lt", "lv", "mk",
      "nb", "nl", "pl", "pt", "ro", "sk", "sl", "sq", "sv", "tr"]) {
    assert(supportedLanguages.canFind(language), language);
    assert(isTranslationLanguage(language), language);
  }
}

version (unittest) {
  private enum xliff = `<?xml version="1.0" encoding="UTF-8"?>
<xliff version="1.2" xmlns="urn:oasis:names:tc:xliff:document:1.2"><file datatype="plaintext" original="self" source-language="en" target-language="de"><body>
<trans-unit id="c1" resname="C1" maxwidth="30"><source>Cancel</source><target>Stornieren</target></trans-unit>
<trans-unit id="c2"><source>Cancel</source><target>Abbrechen</target></trans-unit>
<trans-unit id="s1"><source>Shop floor</source><target>Fertigung</target></trans-unit>
</body></file></xliff>`;

  private CompanyMltr activeMltr(TranslationPorts p) {
    auto m = p.mltrs.create(createCommand(t, jane, "", CompanyMltrInput("Own", "")));
    p.mltrs.addFile(t, m.id, "own.xlf", "", xliff, jane);
    return p.mltrs.activate(t, m.id, jane);
  }

  private UploadFile fileFor(const TranslationProject project, string name, string content) {
    UploadFile u = {tenantId: t, caller: jane, projectId: project.id.value, name: name, data: content.representation};
    return u;
  }
}

/// Company MLTR: files, activation, use, protection.
unittest {
  auto p = container().ports;
  auto m = p.mltrs.create(createCommand(t, jane, "", CompanyMltrInput("Own", "")));
  assert(m.id.value == "1" && !m.isActive);
  assert(fails(Kind.conflict, () { p.mltrs.create(createCommand(t, jane, "", CompanyMltrInput("Own", ""))); }));
  assert(fails(Kind.ruleViolation, () { p.mltrs.activate(t, m.id, jane); }), "no files");
  assert(fails(Kind.invalid, () { p.mltrs.addFile(t, m.id, "a.xlf", "", "<html/>", jane); }));
  assert(fails(Kind.ruleViolation, () {
      p.mltrs.addFile(t, m.id, "a.xlf", "", xliff.replace(`id="c2"`, `id="c1"`).replace(`resname="C1" `, ""), jane);
    }), "a key twice");
  assert(p.mltrs.addFile(t, m.id, "own.xlf", "", xliff, jane).length == 1);
  p.mltrs.addFile(t, m.id, "own.xlf", "", xliff, jane);
  assert(p.mltrs.files(t, m.id, jane).length == 1, "the same name replaces the file");
  m = p.mltrs.activate(t, m.id, jane);
  assert(m.isActive && m.unitCount == 3 && m.sourceLanguage == "en" && m.targetLanguages == ["de"]);

  ProjectInput i = {name: "Plant", targetLanguages: ["de", "fr"], companyMltrId: m.id.value};
  auto project = p.projects.create(createCommand(t, jane, "", i));
  assert(fails(Kind.conflict, () { p.mltrs.remove(t, m.id, jane); }), "in use");
  auto text = p.texts.create(createCommand(t, jane, "", ProjectTextInput(project.id.value, "T", "Shop floor")));
  p.projects.translate(t, project.id, false, jane);
  auto de = translationFor(p.texts.get(t, text.id, jane).translations, "de");
  assert(de.text == "Fertigung" && de.provider == TranslationProvider.companyMltr && de.qualityScore == 99);
  assert(translationFor(p.texts.get(t, text.id, jane).translations, "fr").provider == TranslationProvider.machineMt);

  p.mltrs.removeFile(t, m.id, p.mltrs.files(t, m.id, jane)[0].id, jane);
  assert(!p.mltrs.get(t, m.id, jane).isActive, "changed: to be activated again");
  i.companyMltrId = "nope";
  i.name = "Other";
  assert(fails(Kind.notFound, () { p.projects.create(createCommand(t, jane, "", i)); }));
}

/// Texts of software: company MLTR, verified translations, machine.
unittest {
  auto p = container().ports;
  auto m = activeMltr(p);
  SoftwareRequest r = {tenantId: t, caller: jane, targetLanguages: ["de"], companyMltrId: m.id.value, units: [
    SoftwareUnit("a", "Shop floor", "XFLD"), SoftwareUnit("b", "Save", "XBUT"), SoftwareUnit("c", "Quantum flux", "XFLD")
  ]};
  auto u = p.software.translate(r);
  assert(u.length == 3 && u[0].unit.key == "a");
  assert(u[0].translations[0].value == "Fertigung" && u[0].translations[0].source == TranslationSource.companyMltr
      && u[0].translations[0].qualityIndex == 99);
  assert(u[1].translations[0].value == "Speichern" && u[1].translations[0].source == TranslationSource.mltr);
  assert(u[2].translations[0].source == TranslationSource.machine && u[2].translations[0].qualityIndex == 25);

  r.statsOnly = true;
  assert(p.software.translate(r)[0].translations[0].value == "");
  r.statsOnly = false;
  r.minQuality = 30;
  assert(p.software.translate(r)[2].translations.length == 0);
  r.minQuality = 0;
  r.enableMachine = false;
  assert(p.software.translate(r)[2].translations.length == 0);
  r.units = [SoftwareUnit("a", "Shop floor", "XFLD", 4)];
  r.enableMachine = true;
  assert(p.software.translate(r)[0].translations.all!(x => x.value.length <= 4), "too long");
  r.units = [SoftwareUnit("a", "Cancel", "", 0, "de", "Abbrechen")];
  assert(p.software.translate(r)[0].translations[0].value == "Abbrechen", "chosen by the search data");
  r.units = [SoftwareUnit("a", "Cancel", "", 0, "de", "Sonstwas")];
  assert(p.software.translate(r)[0].translations.length == 0);
  r.units = [SoftwareUnit("a", "Save")];
  r.targetLanguages = null;
  assert(p.software.translate(r)[0].translations.length > 20, "all languages");
  r.companyMltrId = "9";
  assert(fails(Kind.notFound, () { p.software.translate(r); }));
  r.caller = Caller.withScopes("vic", [readScope]);
  assert(fails(Kind.forbidden, () { p.software.translate(r); }));
}

/// Projects with files: upload, translate, edit, review, download.
unittest {
  import std.zip : ZipArchive;

  auto c = container();
  auto p = c.ports;
  ProjectInput i = {name: "App", targetLanguages: ["de", "fr"], projectType: "file", postEditingRequired: true};
  auto project = p.projects.create(createCommand(t, jane, "", i));
  assert(project.reviewRequired, "the post-editing includes the review");
  auto none = ProjectFileId.init;
  assert(fails(Kind.conflict, () { p.files.execute(t, project.id, none, jane); }), "no files");
  auto f = p.files.upload(fileFor(project, "i18n/app.properties", "#XBUT,10: on a button\nsave=Save\nbye=Goodbye\n"));
  assert(f.textCount == 2 && fails(Kind.conflict, () { p.files.download(t, project.id, none, null, jane); }), "not translated");
  assert(fails(Kind.invalid, () { p.files.upload(fileFor(project, "../app.properties", "a=b")); }));
  assert(fails(Kind.invalid, () { p.files.upload(fileFor(project, "app.exe", "a=b")); }));
  p.files.upload(fileFor(project, "b.json", `{"x": {"save": "Save"}}`));
  auto texts = p.texts.byProject(t, project.id, jane);
  auto save = texts.find!(x => x.name == "save")[0];
  assert(texts.length == 3 && save.textTypeCode == "XBUT" && save.maxLength == 10, "length and type come from the file");

  auto job = p.files.execute(t, project.id, none, jane);
  assert(fails(Kind.conflict, () { p.files.execute(t, project.id, f.id, jane); }), "already running");
  assert(fails(Kind.conflict, () { p.files.remove(t, project.id, f.id, jane); }));
  assert(p.jobs.process(t, job.id, jane).status == JobStatus.completed);

  string[string] unzipped(ProjectFileId file, string[] languages) @trusted {
    auto archive = new ZipArchive(p.files.download(t, project.id, file, languages, jane).dup);
    string[string] found;
    foreach (name, m; archive.directory)
      found[name] = cast(string) archive.expand(m).idup;
    return found;
  }

  auto all = unzipped(none, null);
  assert(all.length == 4 && all["i18n/app_de.properties"].canFind("save=Speichern") && all["i18n/app_de.properties"].startsWith("#XBUT"));
  assert(parseJsonString(all["b_de.json"])["x"]["save"].get!string == "Speichern");
  assert(unzipped(f.id, ["fr"]).length == 1);

  // first the post-editing, then the review
  assert(fails(Kind.conflict, () { p.texts.review(t, save.id, "de", jane); }));
  p.texts.finishPostEditing(t, save.id, "de", jane);
  p.texts.sendBack(t, save.id, "de", jane);
  assert(fails(Kind.conflict, () { p.texts.review(t, save.id, "de", jane); }));
  p.texts.setTranslation(t, save.id, "de", "Sichern", jane);
  p.texts.finishPostEditing(t, save.id, "de", jane);
  save = p.texts.review(t, save.id, "de", jane);
  assert(translationFor(save.translations, "de").reviewed && !translationFor(save.translations, "fr").reviewed);

  // the same file again: what did not change keeps its translation
  auto again = p.files.upload(fileFor(project, "i18n/app.properties", "#XBUT,10: on a button\nsave=Save\nbye=See you\nnew=Close\n"));
  assert(again.id == f.id && p.files.list(t, project.id, jane).length == 2);
  texts = p.texts.byProject(t, project.id, jane).filter!(x => x.fileId == f.id).array;
  assert(texts.length == 3 && translationFor(texts.find!(x => x.name == "save")[0].translations, "de").text == "Sichern");
  assert(texts.find!(x => x.name == "bye")[0].translations.length == 0);

  // everything survives a backup, and nothing remains of a deleted project
  auto admin = Caller.withScopes("root", [readScope, writeScope, adminScope]);
  auto backup = p.backups.create(t, false, admin);
  p.projects.remove(t, project.id, jane);
  assert(c.repositories.files.findAll(t).length == 0 && c.repositories.texts.findAll(t).length == 0);
  p.backups.restore(t, backup, admin);
  assert(p.files.list(t, project.id, jane).length == 2 && p.texts.byProject(t, project.id, jane).length == 4);
}

/// Documents: languages that are recognized or named by the file, markup, binary content, expiry.
unittest {
  auto c = container();
  auto p = c.ports;
  TranslateDocumentRequest r = {tenantId: t, caller: jane, targetLanguage: "de", contentType: "text/html",
    content: "<p title=\"Save\">Please save the changes before you <b>cancel</b> this.</p><script>Save</script>"};
  auto d = p.translate.translateDocument(r);
  assert(d.sourceLanguage == "en" && d.translatedContent.endsWith("</p><script>Save</script>") && d.translatedContent.canFind("<b>"));
  r.content = "12345";
  assert(fails(Kind.invalid, () { p.translate.translateDocument(r); }), "no language");
  TranslateDocumentRequest x = {tenantId: t, caller: jane, contentType: "application/x-xliff+xml", content: xliff.replace("Abbrechen", "")};
  d = p.translate.translateDocument(x);
  assert(d.sourceLanguage == "en" && d.targetLanguage == "de" && d.translatedContent.canFind("<target"));

  JobInput i = {jobType: "document", targetLanguage: "de", content: "Please save the changes before you cancel this.", temporary: true};
  auto job = p.jobs.create(createCommand(t, jane, "", i));
  assert(job.sourceLanguage == "en" && job.temporary);
  p.jobs.processPending(t, 0, jane);
  auto old = c.repositories.jobs.findById(t, job.id);
  assert(old.status == JobStatus.completed);
  old.createdAt -= 4L * 24 * 3600 * 10_000_000;
  c.repositories.jobs.save(old);
  auto later = container();
  later.repositories.jobs.save(old);
  later.ports.jobs.processPending(t, 0, jane);
  assert(later.repositories.jobs.findById(t, job.id).isNull, "deleted after three days");
}
