/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The REST API as vibe.web.rest interfaces: the contract that clients program against.
///
/// The server side is http.controllers.rest, which drives the same generic engine as OData (query options,
/// PATCH, scopes). tests/http.d holds the two together: it calls a running service through these interfaces.
/// Errors are RestException; see errorText.
module uim.platform.translation.presentation.rest.api;

import vibe.web.common : bodyParam, method, path, queryParam;
import vibe.http.common : HTTPMethod;
import uim.platform.translation.application.dtos;
import uim.platform.translation.presentation.rest.types;

@safe:

/// A maintained resource. filter and orderby are OData expressions: status eq 'active', name desc.
interface IResourceApi(TInput, TRow) {
@safe:
  @path("/") @method(HTTPMethod.GET) @queryParam("filter", "filter") @queryParam("orderby", "orderby") @queryParam("search", "search")
  @queryParam("top", "top") @queryParam("skip", "skip")
  Page!TRow list(string filter = "", string orderby = "", string search = "", uint top = 100, uint skip = 0);

  @path("/") @method(HTTPMethod.POST) @bodyParam("record")
  TRow create(Draft!TInput record);

  @path(":id") @method(HTTPMethod.GET)
  TRow get(string _id);

  /// Only the members that were set change.
  @path(":id") @method(HTTPMethod.PATCH) @bodyParam("record")
  TRow change(string _id, Draft!TInput record);

  @path(":id") @method(HTTPMethod.DELETE)
  void remove(string _id);
}

/// The audit log can only be read.
interface ILogApi {
@safe:
  @path("/") @method(HTTPMethod.GET) @queryParam("filter", "filter") @queryParam("orderby", "orderby") @queryParam("search", "search")
  @queryParam("top", "top") @queryParam("skip", "skip")
  Page!LogRow list(string filter = "", string orderby = "", string search = "", uint top = 100, uint skip = 0);

  @path(":id") @method(HTTPMethod.GET)
  LogRow get(string _id);

  /// Remove the entries that are older than the retention time.
  @path("purge") @method(HTTPMethod.POST)
  PurgeRow purge();
}

/// Reference data, the same for every tenant.
interface IReferenceApi(TRow) {
@safe:
  @path("/") @method(HTTPMethod.GET) @queryParam("search", "search") @queryParam("top", "top") @queryParam("skip", "skip")
  Page!TRow list(string search = "", uint top = 100, uint skip = 0);

  @path(":id") @method(HTTPMethod.GET)
  TRow get(string _id);
}

/// Everything below the REST root; the tenant is that of the token.
interface ITranslationApi {
@safe:
  @path("projects") @property IResourceApi!(ProjectInput, ProjectRow) projects();
  @path("texts") @property IResourceApi!(ProjectTextInput, TextRow) texts();
  @path("glossaries") @property IResourceApi!(GlossaryEntryInput, GlossaryRow) glossaries();
  @path("company-mltrs") @property IResourceApi!(CompanyMltrInput, CompanyMltrRow) companyMltrs();
  @path("jobs") @property IResourceApi!(JobInput, JobRow) jobs();
  @path("languages") @property IReferenceApi!LanguageRow languages();
  @path("domains") @property IReferenceApi!DomainRow domains();
  @path("text-types") @property IReferenceApi!TextTypeRow textTypes();
  @path("providers") @property IReferenceApi!ProviderRow providers();
  @path("tenants") @property IResourceApi!(TenantInput, TenantRow) tenants();
  @path("users") @property IResourceApi!(UserInput, UserRow) users();
  @path("roles") @property IResourceApi!(RoleInput, RoleRow) roles();
  @path("logs") @property ILogApi logs();

  // translate without a project
  @path("translate") @method(HTTPMethod.POST) @bodyParam("request")
  TranslationAnswer translate(TextsBody request);
  @path("documents/translate") @method(HTTPMethod.POST) @bodyParam("request")
  DocumentAnswer translateDocument(DocumentBody request);

  // the life cycle of projects, texts and jobs
  @path("projects/:id/activate") @method(HTTPMethod.POST)
  ProjectRow activateProject(string _id);
  @path("projects/:id/archive") @method(HTTPMethod.POST)
  ProjectRow archiveProject(string _id);
  @path("projects/:id/reopen") @method(HTTPMethod.POST)
  ProjectRow reopenProject(string _id);
  /// force: also the texts that have a translation.
  @path("projects/:id/translate") @method(HTTPMethod.POST) @bodyParam("force", "force")
  ProjectRow translateProject(string _id, bool force = false);
  @path("texts/:id/translate") @method(HTTPMethod.POST)
  TextRow translateText(string _id);
  @path("texts/:id/set-translation") @method(HTTPMethod.POST) @bodyParam("language", "language") @bodyParam("text", "text")
  TextRow setTranslation(string _id, string language, string text);
  /// Confirm a translation, or all of them (language "").
  @path("texts/:id/review") @method(HTTPMethod.POST) @bodyParam("language", "language")
  TextRow reviewText(string _id, string language = "");
  @path("texts/:id/finish-post-editing") @method(HTTPMethod.POST) @bodyParam("language", "language")
  TextRow finishPostEditing(string _id, string language = "");
  @path("texts/:id/send-back") @method(HTTPMethod.POST) @bodyParam("language", "language")
  TextRow sendBackText(string _id, string language = "");
  /// Check the uploaded files of a company MLTR and offer their translations.
  @path("company-mltrs/:id/activate") @method(HTTPMethod.POST)
  CompanyMltrRow activateMltr(string _id);
  @path("company-mltrs/:id/files") @method(HTTPMethod.GET)
  Page!MltrFileRow mltrFiles(string _id);
  @path("company-mltrs/:id/files/:file") @method(HTTPMethod.DELETE)
  void removeMltrFile(string _id, string _file);
  @path("jobs/:id/process") @method(HTTPMethod.POST)
  JobRow processJob(string _id);
  @path("jobs/:id/cancel") @method(HTTPMethod.POST)
  JobRow cancelJob(string _id);
  @path("jobs/:id/retry") @method(HTTPMethod.POST)
  JobRow retryJob(string _id);
  /// Run the waiting jobs now; limit 0 = all.
  @path("process-jobs") @method(HTTPMethod.POST) @bodyParam("limit", "limit")
  JobRunAnswer processJobs(uint limit = 0);

  @path("users/:id/unlock") @method(HTTPMethod.POST)
  UserRow unlockUser(string _id);

  @path("statistics") @method(HTTPMethod.GET)
  StatisticsRow statistics();
  @path("settings") @method(HTTPMethod.GET)
  SettingsRow settings();
  @path("settings") @method(HTTPMethod.PATCH) @bodyParam("record")
  SettingsRow changeSettings(Draft!TenantSettingsInput record);
  @path("notifications") @method(HTTPMethod.GET)
  Page!NotificationRow notifications();
  @path("search") @method(HTTPMethod.GET) @queryParam("q", "q") @queryParam("top", "top")
  Page!SearchRow search(string q, uint top = 20);
}

/// The built-in login, below /auth.
interface IAuthApi {
@safe:
  @path("config") @method(HTTPMethod.GET)
  AuthConfig configuration();
  @path("login") @method(HTTPMethod.POST) @bodyParam("credentials")
  LoginAnswer login(Credentials credentials);
  @path("me") @method(HTTPMethod.GET)
  Me me();
  @path("password") @method(HTTPMethod.POST) @bodyParam("change")
  void changePassword(PasswordChange change);
  @path("logout") @method(HTTPMethod.POST)
  void logout();
}
