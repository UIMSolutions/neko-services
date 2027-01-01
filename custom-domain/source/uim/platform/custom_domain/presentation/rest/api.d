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
module uim.platform.custom_domain.presentation.rest.api;

import vibe.web.common : bodyParam, method, path, queryParam;
import vibe.http.common : HTTPMethod;
import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.presentation.rest.types;

@safe:

/// A maintained resource. filter and orderby are OData expressions: status eq 'active', domainName desc.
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

/// Everything below the REST root; the tenant is that of the token.
interface ICustomDomainApi {
@safe:
  @path("domains") @property IResourceApi!(CustomDomainInput, DomainRow) domains();
  @path("keys") @property IResourceApi!(PrivateKeyInput, PrivateKeyRow) keys();
  @path("certificates") @property IResourceApi!(CertificateInput, CertificateRow) certificates();
  @path("tls-configurations") @property IResourceApi!(TlsConfigurationInput, TlsConfigurationRow) tlsConfigurations();
  @path("mappings") @property IResourceApi!(DomainMappingInput, MappingRow) mappings();
  @path("trusted-certificates") @property IResourceApi!(TrustedCertificateInput, TrustedCertificateRow) trustedCertificates();
  @path("dns-records") @property IResourceApi!(DnsRecordInput, DnsRecordRow) dnsRecords();
  @path("tenants") @property IResourceApi!(TenantInput, TenantRow) tenants();
  @path("users") @property IResourceApi!(UserInput, UserRow) users();
  @path("roles") @property IResourceApi!(RoleInput, RoleRow) roles();
  @path("logs") @property ILogApi logs();

  @path("domains/:id/activate") @method(HTTPMethod.POST)
  DomainRow activateDomain(string _id);
  @path("domains/:id/deactivate") @method(HTTPMethod.POST)
  DomainRow deactivateDomain(string _id);
  @path("certificates/:id/activate") @method(HTTPMethod.POST) @bodyParam("activation")
  CertificateRow activateCertificate(string _id, ActivationBody activation);
  @path("certificates/:id/deactivate") @method(HTTPMethod.POST)
  CertificateRow deactivateCertificate(string _id);
  /// A successor without a chain, with a new key pair: sign its request, upload the chain, activate it.
  @path("certificates/:id/renew") @method(HTTPMethod.POST)
  CertificateRow renewCertificate(string _id);
  /// Compare the record with the DNS.
  @path("dns-records/:id/check") @method(HTTPMethod.POST)
  DnsRecordRow checkDnsRecord(string _id);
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
