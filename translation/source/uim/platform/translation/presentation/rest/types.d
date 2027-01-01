/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The records that the REST API exchanges, as typed values.
///
/// Reading is tolerant: a member that the server does not send, or sends as null, keeps its default,
/// and unknown members are ignored. So a client and a server of different versions understand each other.
/// Points in time are ISO 8601 texts, "" if not set.
module uim.platform.translation.presentation.rest.types;

import std.traits : FieldNameTuple;
import vibe.data.json : Json;
import uim.platform.translation.application.dtos;
import uim.platform.translation.base;
import uim.platform.translation.support.framework : isObject;

mixin(ShowModule!());

@safe:

/// A value from JSON, or its default.
private T valueOf(T)(Json v) @trusted {
  static if (is(T == string))
    return v.type == Json.Type.string ? v.get!string : "";
  else static if (is(T == bool))
    return v.type == Json.Type.bool_ && v.get!bool;
  else static if (is(T == long))
    return v.type == Json.Type.int_ ? v.get!long : v.type == Json.Type.float_ ? cast(long) v.get!double : 0;
  else static if (is(T == U[], U)) {
    T list;
    if (v.type == Json.Type.array)
      foreach (e; v)
        list ~= valueOf!U(e);
    return list;
  } else static if (is(T == V[string], V)) {
    T map;
    if (v.isObject)
      foreach (string name, e; v)
        map[name] = valueOf!V(e);
    return map;
  } else
    return T.fromJson(v);
}

private Json jsonOf(T)(const T v) @trusted {
  static if (is(T == string) || is(T == bool) || is(T == long))
    return Json(v);
  else static if (is(T == U[], U)) {
    auto list = Json.emptyArray;
    foreach (e; v)
      list ~= jsonOf!U(e);
    return list;
  } else static if (is(T == V[string], V)) {
    auto map = Json.emptyObject;
    foreach (name, e; v)
      map[name] = jsonOf!V(e);
    return map;
  } else
    return v.toJson;
}

/// Conversion of a struct from and to JSON, used by vibe.web.rest.
mixin template JsonRecord() {
  static typeof(this) fromJson(Json j) @safe {
    typeof(this) r;
    static foreach (name; FieldNameTuple!(typeof(this)))
      if (j.isObject && name in j)
        __traits(getMember, r, name) = valueOf!(typeof(__traits(getMember, r, name)))(j[name]);
    return r;
  }

  Json toJson() const @safe {
    auto j = Json.emptyObject;
    static foreach (name; FieldNameTuple!(typeof(this)))
      j[name] = jsonOf!(typeof(__traits(getMember, typeof(this).init, name)))(__traits(getMember, this, name));
    return j;
  }
}

/// A new or changed record: only the members that were set are sent, all others keep
/// their default (new) or their value (change).
struct Draft(TInput) {
  string id; /// of a new user, role or tenant; ignored elsewhere
  Changes!TInput changes;

  /// draft.set!"name"("…").set!"maxLength"(40)
  ref Draft set(string member, V)(V value) return {
    __traits(getMember, changes.values, member) = value;
    changes.set(member);
    return this;
  }

  Json toJson() const @safe {
    auto j = Json.emptyObject;
    if (id.length)
      j["id"] = id;
    static foreach (name; FieldNameTuple!TInput)
      if (changes.has(name))
        j[name] = jsonOf!(typeof(__traits(getMember, TInput.init, name)))(__traits(getMember, changes.values, name));
    return j;
  }

  static Draft fromJson(Json j) @safe {
    Draft d;
    d.id = "id" in j ? valueOf!string(j["id"]) : "";
    static foreach (name; FieldNameTuple!TInput)
      if (name in j)
        d.set!name(valueOf!(typeof(__traits(getMember, TInput.init, name)))(j[name]));
    return d;
  }
}

/// A draft with every member of an input.
Draft!TInput draftOf(TInput)(TInput values, string id = "") {
  Draft!TInput d;
  d.id = id;
  static foreach (name; FieldNameTuple!TInput)
    d.set!name(__traits(getMember, values, name));
  return d;
}

/// A page of a list. nextSkip: 0 = the last one.
struct Page(T) {
  T[] items;
  long totalCount;
  long nextSkip;
  mixin JsonRecord;
}

struct ProjectRow {
  string id, tenantId, name, description, projectType, sourceLanguage, provider, domainName, repositoryUrl, baseBranch, abapSystemId,
    companyMltrId, fileType, status, lastTranslatedAt, createdAt, createdBy, updatedAt, updatedBy;
  string[] targetLanguages;
  long textCount, completionPercent;
  bool reviewRequired, postEditingRequired, escapeNonAscii;
  mixin JsonRecord;
}

/// The translation of a text into one language.
struct TextTranslationRow {
  string language, text, provider, translatedAt;
  long qualityScore, glossaryHits;
  bool reviewed, postEdited;
  mixin JsonRecord;
}

struct TextRow {
  string id, tenantId, projectId, projectName, fileId, name, sourceText, textType, textTypeCode, context, status, createdAt, createdBy, updatedAt, updatedBy;
  TextTranslationRow[] translations;
  long maxLength;
  mixin JsonRecord;

  /// The translation into a language, "" if there is none.
  string translation(string language) const {
    foreach (t; translations)
      if (t.language == language)
        return t.text;
    return "";
  }
}

struct GlossaryRow {
  string id, tenantId, name, sourceLanguage, targetLanguage, sourceTerm, targetTerm, domainName, context, createdAt, createdBy,
    updatedAt, updatedBy;
  bool mandatory, caseSensitive;
  mixin JsonRecord;
}

struct JobRow {
  string id, tenantId, name, jobType, projectId, projectName, fileId, fileName, encoding, sourceLanguage, targetLanguage, provider, domainName, contentType,
    content, translatedContent, qualityLevel, status, statusMessage, startedAt, completedAt, createdAt, createdBy, updatedAt, updatedBy;
  long characterCount, qualityScore, glossaryHits, attempts;
  mixin JsonRecord;
}

/// Own translations that are used again.
struct CompanyMltrRow {
  string id, tenantId, name, description, status, sourceLanguage, activatedAt, createdAt, createdBy, updatedAt, updatedBy;
  string[] targetLanguages;
  long unitCount;

  mixin JsonRecord;
}

/// An XLIFF file of a company MLTR.
struct MltrFileRow {
  string id, name, description, sourceLanguage, targetLanguage, domainName, objectName, createdAt, createdBy;
  long unitCount;

  mixin JsonRecord;
}

struct LanguageRow {
  string id, name, nativeName;
  bool rightToLeft;
  mixin JsonRecord;
}

/// A subject area that selects terminology.
struct DomainRow {
  string id, name;
  mixin JsonRecord;
}

struct TextTypeRow {
  string id, name, description;
  long recommendedMaxLength;
  mixin JsonRecord;
}

struct ProviderRow {
  string id, name, description;
  bool available;
  mixin JsonRecord;
}

/// Texts to translate. What is "" gets the default of the tenant.
struct TextsBody {
  string sourceLanguage, targetLanguage;
  string[] texts;
  string provider, domainName, textType;
  mixin JsonRecord;
}

struct TranslatedTextRow {
  string sourceText, translatedText, qualityLevel;
  long qualityScore, glossaryHits;
  bool truncationRisk;
  mixin JsonRecord;
}

struct TranslationAnswer {
  string sourceLanguage, targetLanguage, provider, domainName, textType;
  long count, averageQuality, glossaryHits;
  TranslatedTextRow[] translations;
  mixin JsonRecord;
}

/// contentType: text/plain, application/json, text/x-java-properties, …
struct DocumentBody {
  string sourceLanguage, targetLanguage, content, contentType, provider, domainName;
  mixin JsonRecord;
}

struct DocumentAnswer {
  string sourceLanguage, targetLanguage, provider, contentType, translatedContent, qualityLevel;
  long characterCount, qualityScore, glossaryHits;
  mixin JsonRecord;
}

struct JobRunAnswer {
  long processed, completed, failed;
  string[] messages;
  mixin JsonRecord;
}

struct TenantRow {
  string id, name, description, plan, status, adminUser, contactEmail, createdAt, createdBy, updatedAt, updatedBy;
  long maxProjects, maxTexts, maxUsers, projectQuota, textQuota, userQuota, projectCount, userCount;
  mixin JsonRecord;
}

/// password is sent, but never answered.
struct UserInput {
  string displayName, email, language, password;
  string[] roles;
  bool locked;
}

struct UserRow {
  string id, tenantId, displayName, email, language, lastLoginAt, createdAt, createdBy, updatedAt, updatedBy;
  string[] roles, scopes;
  bool locked, temporarilyLocked;
  long failedLogins;
  mixin JsonRecord;
}

struct RoleRow {
  string id, tenantId, name, description, createdAt, createdBy, updatedAt, updatedBy;
  string[] scopes;
  bool builtIn;
  long userCount;
  mixin JsonRecord;
}

struct LogRow {
  string id, tenantId, category, severity, eventType, subject, actor, message, details, createdAt;
  mixin JsonRecord;
}

struct StatisticsRow {
  string tenantId, lastTranslatedAt;
  long projects, projectsActive, projectsCompleted, projectsArchived, texts, textsTranslated, textsReviewed, translations,
    averageQuality, glossaryEntries, glossaryMandatory, jobs, jobsPending, jobsCompleted, jobsFailed, jobsCancelled,
    charactersTranslated, projectQuota, textQuota;
  string[] targetLanguages;
  mixin JsonRecord;
}

struct SettingsRow {
  string tenantId, defaultLanguage, defaultProvider, updatedAt, updatedBy;
  long logRetentionDays;
  mixin JsonRecord;
}

struct NotificationRow {
  string id, kind, priority, title, description, createdAt, targetType, targetId;
  mixin JsonRecord;
}

struct SearchRow {
  string type, id, title, description;
  long score;
  mixin JsonRecord;
}

struct PurgeRow {
  long entries;
  mixin JsonRecord;
}

struct ImportProblemRow {
  string resource, message;
  long row;
  mixin JsonRecord;
}

struct ImportReport {
  long created, updated, skipped;
  ImportProblemRow[] problems;
  mixin JsonRecord;
}

struct RestoreReport {
  long tenants, records;
  string createdAt;
  mixin JsonRecord;
}

// ── login ─────────────────────────────────────────────────────────────────

struct Credentials {
  string username, password;
  string tenant; /// "" = the provider tenant
  mixin JsonRecord;
}

struct LoginUser {
  string id, displayName, email, language, tenant;
  string[] roles, scopes;
  mixin JsonRecord;
}

struct LoginAnswer {
  string access_token, token_type;
  long expires_in; /// seconds
  LoginUser user;
  mixin JsonRecord;
}

struct Me {
  bool authenticated;
  string mode, user, displayName, tenant, language, email;
  string[] scopes, roles;
  mixin JsonRecord;
}

struct AuthConfig {
  string mode, loginUrl, defaultTenant, defaultLanguage;
  bool loginRequired;
  string[] languages;
  mixin JsonRecord;
}

struct PasswordChange {
  string currentPassword, newPassword;
  mixin JsonRecord;
}

// ── health ────────────────────────────────────────────────────────────────

struct ComponentStatus {
  string status, kind;
  mixin JsonRecord;
}

struct HealthAnswer {
  string status; /// UP, DOWN
  string service, mode, storage, security;
  ComponentStatus[string] components;
  mixin JsonRecord;
}

///
unittest {
  import vibe.data.json : deserializeJson, parseJsonString, serializeToJson;

  auto r = deserializeJson!TextRow(parseJsonString(
      `{"id": "t", "translations": [{"language": "de", "text": "Ja", "reviewed": true}], "maxLength": null, "surprise": {"x": 1}}`));
  assert(r.id == "t" && r.translation("de") == "Ja" && r.translations[0].reviewed && r.translation("fr") == "" && r.maxLength == 0);
  auto p = deserializeJson!(Page!ProjectRow)(parseJsonString(`{"items": [{"textCount": 6}, {"targetLanguages": ["de"]}], "totalCount": 2}`));
  assert(p.items[0].textCount == 6 && p.items[1].targetLanguages == ["de"] && p.totalCount == 2 && p.nextSkip == 0);

  Draft!ProjectTextInput d;
  d.set!"sourceText"("Save").set!"maxLength"(60);
  assert(serializeToJson(d) == parseJsonString(`{"sourceText": "Save", "maxLength": 60}`));
  assert(deserializeJson!(Draft!ProjectTextInput)(serializeToJson(d)) == d);
  assert(draftOf(RoleInput("R", "", ["Read"]), "r").toJson == parseJsonString(
      `{"id": "r", "name": "R", "description": "", "scopes": ["Read"]}`));
}
