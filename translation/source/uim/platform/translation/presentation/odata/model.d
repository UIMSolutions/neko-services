/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The EDM model of the service — the single description that drives the
/// OData v4 endpoint, the REST adapter and the command line.
///
/// Scopes: Read (all reads), Write (projects, texts, glossary, jobs and
///         translations), Admin (users, roles, the audit log and the tenant
///         registry).
module uim.platform.translation.presentation.odata.model;

import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

enum string odataNamespace = "uim.translation";

ODataServiceModel translationModel() {
  auto m = new ODataServiceModel(odataNamespace, "TranslationService", "Translation Hub");

  complexTypeOf!TextTranslation(m);
  describe!TranslationProject(m.entitySet("TranslationProjects", "TranslationProject").tenantAware())
    .required("name")
    .computed("status", "textCount", "completionPercent", "lastTranslatedAt")
    .writable()
    .titled("Project", "Projects", "name", "description")
    .columns("name", "projectType", "sourceLanguage", "targetLanguagesText", "status", "completionPercent")
    .filters("status", "projectType", "sourceLanguage", "provider")
    .scopes(readScope, writeScope);

  describe!ProjectText(m.entitySet("ProjectTexts", "ProjectText").tenantAware())
    .property("projectName", Edm.string_, "Project")
    .required("projectId", "name", "sourceText")
    .computed("projectName", "fileId", "textTypeCode", "translations", "status")
    .immutableProps("projectId")
    .writable()
    .titled("Text", "Texts", "name", "sourceText")
    .columns("name", "projectName", "sourceText", "textType", "status")
    .filters("projectId", "status", "textType")
    .scopes(readScope, writeScope);

  describe!GlossaryEntry(m.entitySet("GlossaryEntries", "GlossaryEntry").tenantAware())
    .property("name", Edm.string_, "Name")
    .required("sourceLanguage", "targetLanguage", "sourceTerm", "targetTerm")
    .computed("name")
    .writable()
    .titled("Glossary Entry", "Glossary", "sourceTerm", "targetTerm")
    .columns("sourceTerm", "targetTerm", "sourceLanguage", "targetLanguage", "domainName", "mandatory")
    .filters("sourceLanguage", "targetLanguage", "domainName", "mandatory")
    .scopes(readScope, writeScope);

  describe!TranslationJob(m.entitySet("TranslationJobs", "TranslationJob").tenantAware())
    .property("projectName", Edm.string_, "Project")
    .computed("name", "projectName", "temporary", "translatedContent", "characterCount", "qualityScore", "qualityLevel", "glossaryHits", "status",
      "statusMessage", "attempts", "startedAt", "completedAt")
    .writable(true, false, true)
    .titled("Job", "Jobs", "name", "statusMessage")
    .columns("name", "jobType", "status", "qualityScore", "createdAt")
    .filters("status", "jobType", "projectId", "provider")
    .scopes(readScope, writeScope);

  describe!CompanyMltr(m.entitySet("CompanyMltrs", "CompanyMltr").tenantAware())
    .required("name")
    .computed("status", "sourceLanguage", "targetLanguages", "unitCount", "activatedAt")
    .writable()
    .titled("Company MLTR", "Company MLTRs", "name", "description")
    .columns("name", "status", "sourceLanguage", "targetLanguagesText", "unitCount")
    .filters("status", "sourceLanguage")
    .scopes(readScope, writeScope);
  referenceSet!Language(m, "Languages", "Language");
  referenceSet!TranslationDomain(m, "TranslationDomains", "TranslationDomain");
  referenceSet!TextTypeInfo(m, "TextTypes", "TextType");
  referenceSet!ProviderInfo(m, "Providers", "Provider");

  describe!TranslationStatistics(m.singletonSet("Statistics", "Statistic").property("tenantId", Edm.string_, "Tenant", false))
    .keyed("tenantId")
    .titled("Statistic", "Statistics", "tenantId")
    .scopes(readScope, "");

  ODataActionDef onId(string name, string type, string label) {
    return m.action(name, type).parameter("id", Edm.string_, false).labelled(label).requires(writeScope);
  }

  onId("ActivateTranslationProject", "TranslationProject", "Activate");
  onId("ArchiveTranslationProject", "TranslationProject", "Archive");
  onId("ReopenTranslationProject", "TranslationProject", "Reopen");
  onId("TranslateTranslationProject", "TranslationProject", "Translate the missing texts").parameter("force", Edm.boolean);
  onId("TranslateProjectText", "ProjectText", "Translate");
  onId("SetTranslationProjectText", "ProjectText", "Set a translation").parameter("language", Edm.string_, false)
    .parameter("text", Edm.string_, false);
  onId("ReviewProjectText", "ProjectText", "Confirm a translation").parameter("language", Edm.string_);
  onId("FinishPostEditingProjectText", "ProjectText", "Finish the post-editing").parameter("language", Edm.string_);
  onId("SendBackProjectText", "ProjectText", "Send back for post-editing").parameter("language", Edm.string_);
  onId("ActivateCompanyMltr", "CompanyMltr", "Activate");
  onId("ProcessTranslationJob", "TranslationJob", "Process now");
  onId("CancelTranslationJob", "TranslationJob", "Cancel");
  onId("RetryTranslationJob", "TranslationJob", "Retry");

  complexTypeOf!TranslatedText(m);
  complexTypeOf!TranslateTextsResult(m);
  complexTypeOf!DocumentTranslationResult(m);
  complexTypeOf!JobRunReport(m);
  complexTypeOf!DemoDataResult(m);
  auto translateTexts = m.action("TranslateTexts", "TranslateTextsResult").parameter("sourceLanguage", Edm.string_, false)
    .parameter("targetLanguage", Edm.string_, false);
  translateTexts.parameters ~= ODataPropertyDef("texts", Edm.string_, false, true);
  translateTexts.parameter("provider").parameter("domainName").parameter("textType").labelled("Translate texts").requires(writeScope);
  m.action("TranslateDocument", "DocumentTranslationResult").parameter("sourceLanguage", Edm.string_)
    .parameter("targetLanguage", Edm.string_, false).parameter("content", Edm.string_, false).parameter("contentType")
    .parameter("encoding").parameter("provider").parameter("domainName").labelled("Translate a document").requires(writeScope);
  m.action("ProcessJobs", "JobRunReport").parameter("limit", Edm.int32).labelled("Process the pending jobs").requires(writeScope);
  m.action("SeedDemoData", "DemoDataResult").labelled("Create demo data in an empty tenant").requires(writeScope);

  administrationModel(m);
  return m;
}

/// Reference data, the same for every tenant.
private void referenceSet(T)(ODataServiceModel m, string name, string type) {
  describe!T(m.entitySet(name, type).property("id", Edm.string_, "Id", false)).writable(false, false, false).scopes(readScope, "");
}

/// A new entity with a chosen key (user name, role, tenant): id is writable, the audit members are computed.
private ODataEntitySetDef keyedByName(ODataEntitySetDef set, string label) {
  return set.property("id", Edm.string_, label, false)
    .property("tenantId", Edm.string_, "Tenant")
    .property("createdAt", Edm.dateTimeOffset, "Created At")
    .property("createdBy", Edm.string_, "Created By")
    .property("updatedAt", Edm.dateTimeOffset, "Changed At")
    .property("updatedBy", Edm.string_, "Changed By")
    .computed("tenantId", "createdAt", "createdBy", "updatedAt", "updatedBy");
}

/// A list valued attribute and its computed text form ("roles" + "rolesText").
private ODataEntitySetDef listed(ODataEntitySetDef set, string name, string label) {
  return set.collection(name, Edm.string_, label).property(name ~ "Text", Edm.string_, label).computed(name ~ "Text");
}

/// Users, roles, tenants (multi tenancy) and the audit log. Passwords are write-only.
private void administrationModel(ODataServiceModel m) {
  keyedByName(m.entitySet("Tenants", "Tenant"), "Tenant")
    .property("name", Edm.string_, "Name")
    .property("description", Edm.string_, "Description")
    .property("plan", Edm.string_, "Plan")
    .property("status", Edm.string_, "Status")
    .property("adminUser", Edm.string_, "Administrator")
    .property("adminPassword", Edm.string_, "Administrator Password")
    .property("contactEmail", Edm.string_, "Contact E-Mail")
    .property("maxProjects", Edm.int32, "Max. Projects")
    .property("maxTexts", Edm.int32, "Max. Texts")
    .property("maxUsers", Edm.int32, "Max. Users")
    .property("projectQuota", Edm.int32, "Project Quota")
    .property("textQuota", Edm.int32, "Text Quota")
    .property("userQuota", Edm.int32, "User Quota")
    .property("projectCount", Edm.int32, "Projects")
    .property("userCount", Edm.int32, "Users")
    .computed("projectQuota", "textQuota", "userQuota", "projectCount", "userCount")
    .writable()
    .titled("Tenant", "Tenants", "name", "id")
    .columns("id", "name", "plan", "status", "projectCount", "userCount")
    .filters("plan", "status")
    .scopes(adminScope, adminScope);

  listed(listed(keyedByName(m.entitySet("Users", "User"), "User")
      .property("displayName", Edm.string_, "Name")
      .property("email", Edm.string_, "E-Mail")
      .property("language", Edm.string_, "Language")
      .property("password", Edm.string_, "Password"), "roles", "Roles"), "scopes", "Scopes")
    .property("locked", Edm.boolean, "Locked")
    .property("temporarilyLocked", Edm.boolean, "Temporarily Locked")
    .property("failedLogins", Edm.int32, "Failed Logins")
    .property("lastLoginAt", Edm.dateTimeOffset, "Last Login")
    .computed("scopes", "temporarilyLocked", "failedLogins", "lastLoginAt")
    .writable()
    .titled("User", "Users", "id", "displayName")
    .columns("id", "displayName", "email", "rolesText", "locked", "lastLoginAt")
    .filters("locked", "language")
    .scopes(adminScope, adminScope);

  listed(keyedByName(m.entitySet("Roles", "Role"), "Role")
      .property("name", Edm.string_, "Name")
      .property("description", Edm.string_, "Description"), "scopes", "Scopes")
    .property("builtIn", Edm.boolean, "Built-in")
    .property("userCount", Edm.int32, "Users")
    .computed("builtIn", "userCount")
    .writable()
    .titled("Role", "Roles", "name", "description")
    .columns("id", "name", "scopesText", "builtIn", "userCount")
    .filters("builtIn")
    .scopes(adminScope, adminScope);

  m.singletonSet("Settings", "TenantSettings") // of the own tenant; "" or 0: default of the service
    .keyed("tenantId")
    .property("tenantId", Edm.string_, "Tenant", false)
    .property("defaultLanguage", Edm.string_, "Default Language")
    .property("defaultProvider", Edm.string_, "Default Provider")
    .property("logRetentionDays", Edm.int32, "Audit Log Retention (Days)")
    .property("updatedAt", Edm.dateTimeOffset, "Changed At")
    .property("updatedBy", Edm.string_, "Changed By")
    .computed("updatedAt", "updatedBy")
    .writable(false, true, false)
    .titled("Settings", "Settings", "tenantId")
    .scopes(readScope, adminScope);

  keyedByName(m.entitySet("LogEntries", "LogEntry"), "Entry")
    .property("category", Edm.string_, "Category")
    .property("severity", Edm.string_, "Severity")
    .property("eventType", Edm.string_, "Event")
    .property("subject", Edm.string_, "Subject")
    .property("actor", Edm.string_, "User")
    .property("message", Edm.string_, "Message")
    .property("details", Edm.string_, "Details")
    .writable(false, false, false)
    .titled("Log Entry", "Audit Log", "message", "eventType")
    .columns("createdAt", "severity", "category", "eventType", "actor", "message")
    .filters("category", "severity", "eventType", "actor", "subject")
    .scopes(adminScope, adminScope);

  m.complexType("PurgeResult").property("entries", Edm.int32, "Entries");
  m.action("UnlockUser", "User").parameter("id", Edm.string_, false).labelled("Unlock").requires(adminScope);
  m.action("PurgeLogs", "PurgeResult").labelled("Purge Old Entries").requires(adminScope);
}

///
unittest {
  auto m = translationModel();
  m.validate();
  assert(m.find("TranslationProjects") !is null && m.find("Statistics").singleton);
  assert(m.findAction("TranslateTexts") !is null && !m.find("TranslationJobs").updatable && !m.find("LogEntries").updatable);
}
