/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The editable attributes of the maintained resources, as plain values.
/// One input type serves create (defaults below for missing members) and
/// update (PATCH: only the sent members change, see Changes!T).
module uim.platform.translation.application.dtos.inputs;

import uim.platform.translation.application.dtos;
import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// Onboarding: adminPassword is the initial password of the tenant's
/// administrator (write-only, only at creation).
struct TenantInput {
  string name;
  string description;
  string plan = "standard";
  string status = "active";
  string adminUser = "admin";
  string adminPassword;
  string contactEmail;
  long maxProjects;
  long maxTexts;
  long maxUsers;
}

struct ProjectInput {
  string name;
  string description;
  string projectType = "api";
  string sourceLanguage = "en";
  string[] targetLanguages;
  string provider; /// "" = configured default
  string domainName;
  string repositoryUrl;
  string baseBranch;
  string abapSystemId;
  string companyMltrId;
  bool reviewRequired;
  bool postEditingRequired;
  bool escapeNonAscii;
  string fileType;
}

struct CompanyMltrInput {
  string name;
  string description;
}

struct ProjectTextInput {
  string projectId; /// id or unique name of the project
  string name; /// text key
  string sourceText;
  string textType = "uiText";
  long maxLength;
  string context;
}

struct GlossaryEntryInput {
  string sourceLanguage;
  string targetLanguage;
  string sourceTerm;
  string targetTerm;
  string domainName;
  string context;
  bool mandatory;
  bool caseSensitive;
}

struct JobInput {
  string jobType = "document";
  string projectId; /// software: id or unique name of the project
  string sourceLanguage; /// software: that of the project
  string targetLanguage; /// software: "" = every target language
  string provider;
  string domainName;
  string contentType = "text/plain";
  string content;
  string encoding; /// "base64": a binary document
  string fileName;
  string fileId; /// software: only the texts of this file
  bool temporary; /// delete it after three days
}

struct TenantSettingsInput {
  string defaultLanguage;
  string defaultProvider;
  long logRetentionDays;
}

struct RoleInput {
  string name;
  string description;
  string[] scopes;
}

/// Create a resource: an optional id ("" = generated) and the input.
struct CreateCommand(TInput) {
  TenantId tenantId;
  Caller caller;
  string id;
  Changes!TInput input;
}

/// Change a resource (PATCH semantics).
struct UpdateCommand(TInput) {
  TenantId tenantId;
  Caller caller;
  string id;
  Changes!TInput changes;
}

/// A create command with every member of the input set (tests, demo data).
CreateCommand!TInput createCommand(TInput)(TenantId t, Caller caller, string id, TInput input) {
  import std.traits : FieldNameTuple;

  CreateCommand!TInput c;
  c.tenantId = t;
  c.caller = caller;
  c.id = id;
  c.input.values = input;
  static foreach (name; FieldNameTuple!TInput)
    c.input.set(name);
  return c;
}

/// An update command changing the given members only.
UpdateCommand!TInput updateCommand(TInput)(TenantId t, Caller caller, string id, TInput values, string[] fields...) {
  UpdateCommand!TInput c;
  c.tenantId = t;
  c.caller = caller;
  c.id = id;
  c.changes.values = values;
  foreach (f; fields)
    c.changes.set(f);
  return c;
}
