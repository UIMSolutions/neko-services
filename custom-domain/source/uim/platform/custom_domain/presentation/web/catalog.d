/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// What the web console shows: lists, forms, actions and references of every
/// resource. The generic pages of the console render it. Labels are keys of
/// the text catalogue.
module uim.platform.custom_domain.presentation.web.catalog;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure.configuration;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

struct UiColumn {
  string name;
  string label;
  string type = "text"; /// text, status, enum, bool, time, link, texts, scopes, of, secret
  string sub; /// property shown as second line
  string second; /// link: property with the id; of: property with the limit
  string target; /// link: key of the resource
  string prefix = "enum."; /// enum: text keys of the values
}

struct UiField {
  string name;
  string label;
  string type = "text"; /// text, area, code, bool, select, multi, list, ref, refs, number, password, email
  bool required;
  bool createOnly;
  string value; /// default of a new object
  string[] options; /// select, multi
  string prefix = "enum."; /// text keys of the options
  string source; /// ref, refs: key of the resource
  string hint; /// text key or example
  bool optionalOnEdit;
}

struct UiAction {
  string name; /// OData action with the parameter id
  string label;
  string icon;
  string[] when; /// allowed statuses, empty = all
  string[] onlyIf; /// one of these boolean properties is set
  bool asksDomains; /// parameter domains
  string confirm; /// text key
}

/// Objects that refer to the shown one.
struct UiRelated {
  string key; /// resource
  string property; /// its property with the id of the shown object
  bool create; /// offer to create one
}

struct UiResource {
  string key; /// path segment; "nav.<key>" and "help.<key>"
  string set; /// entity set
  string type; /// type of search hits and notification targets
  string term; /// "term.<term>"
  string group;
  string icon;
  string readScope;
  string writeScope;
  string order = "name";
  bool descending;
  string title = "name";
  string filter; /// property of the filter above the list
  string filterLabel = "field.status";
  string[] filterValues;
  UiColumn[] columns;
  UiField[] fields;
  UiAction[] actions;
  UiColumn[] facts; /// additional read-only properties of the object page
  UiRelated[] related;
  bool noCreate;
  bool noEdit;
  bool noDelete;
  bool localLogin; /// only with the built-in login
  bool providerOnly;
  string locked; /// boolean property that forbids the deletion
  string confirmDelete = "ui.confirmDelete";
}

/// All resources in the order of the navigation.
const(UiResource)[] uiResources() {
  static const(UiResource)[] all; // built once per thread
  if (all.length == 0)
    all = buildResources();
  return all;
}

/// null if there is no such resource.
const(UiResource)* uiResource(string key) {
  auto found = uiResources.find!(r => r.key == key);
  return found.length ? &found[0] : null;
}

/// By the type of a search hit or notification ("domain").
const(UiResource)* uiResourceOfType(string type) {
  auto found = uiResources.find!(r => r.type == type);
  return found.length ? &found[0] : null;
}

private UiResource[] buildResources() {
  auto status = UiColumn("status", "field.status", "status");
  auto changed = UiColumn("updatedAt", "field.changed", "time");
  auto validTo = UiColumn("validTo", "field.validTo", "time");
  auto domain = UiColumn("domainName", "term.domain", "link", second: "customDomainId", target: "domains");
  auto domainField = UiField("customDomainId", "term.domain", "ref", true, true, source: "domains");
  auto name = UiField("name", "field.name", required: true);
  auto description = UiField("description", "field.description", "area");
  auto organization = UiField("organizationId", "field.organizationId");
  auto space = UiField("spaceId", "field.spaceId");
  auto certificateFacts = [
    UiColumn("issuerDn", "field.issuer"), UiColumn("serialNumber", "field.serialNumber"),
    UiColumn("fingerprint", "field.fingerprint"), UiColumn("validFrom", "field.validFrom", "time")
  ];

  return [
    // ── domains ─────────────────────────────────────────────────────────
    UiResource("domains", "Domains", "domain", "domain", "domains", "world", readScope, writeScope,
      order: "domainName", title: "domainName", filter: "status", filterValues: domainEnumValues!DomainStatus,
      columns: [
        UiColumn("domainName", "field.domainName"), status, UiColumn("environment", "field.environment", "enum"),
        UiColumn("certificateName", "term.certificate", "link", second: "activeCertificateId", target: "certificates"),
        UiColumn("tlsConfigurationName", "term.tls", "link", second: "tlsConfigurationId", target: "tls"),
        UiColumn("mappingCount", "nav.mappings")
      ],
      fields: [
        UiField("domainName", "field.domainName", required: true, createOnly: true, hint: "shop.example.com, *.example.com"),
        UiField("environment", "field.environment", "select", options: domainEnumValues!DomainEnvironment),
        UiField("tlsConfigurationId", "term.tls", "ref", source: "tls"), organization, space,
        UiField("sharedWithOrgs", "field.sharedWithOrgs", hint: "ui.listHint"), UiField("isShared", "field.isShared", "bool"),
        UiField("clientAuthEnabled", "field.clientAuth", "bool")
      ],
      actions: [
        UiAction("ActivateDomain", "ui.activate", "player-play", ["pending", "inactive", "error", "deactivated"]),
        UiAction("DeactivateDomain", "ui.deactivate", "player-stop", ["active"])
      ],
      related: [UiRelated("mappings", "customDomainId", true), UiRelated("dns", "customDomainId", true),
        UiRelated("trusted", "customDomainId", true)]),
    UiResource("mappings", "Mappings", "mapping", "mapping", "domains", "route", readScope, writeScope,
      order: "customRoute", title: "customRoute", filter: "status", filterValues: domainEnumValues!MappingStatus,
      columns: [
        UiColumn("customRoute", "field.customRoute"), UiColumn("standardRoute", "field.standardRoute"),
        UiColumn("applicationName", "field.applicationName"), domain, status
      ],
      fields: [
        domainField, UiField("customRoute", "field.customRoute", required: true, hint: "shop.example.com/app"),
        UiField("standardRoute", "field.standardRoute", required: true, hint: "shop.cfapps.eu10.hana.ondemand.com"),
        UiField("applicationName", "field.applicationName"),
        UiField("mappingType", "field.type", "select", options: domainEnumValues!MappingType),
        UiField("status", "field.status", "select", options: domainEnumValues!MappingStatus), organization, space
      ]),
    UiResource("dns", "DnsRecords", "dns", "dns", "domains", "server-2", readScope, writeScope,
      order: "hostname", title: "hostname", filter: "validationStatus", filterLabel: "field.validation",
      filterValues: domainEnumValues!DnsValidationStatus,
      columns: [
        UiColumn("hostname", "field.hostname"), UiColumn("recordType", "field.type", "enum"), UiColumn("value", "field.value"),
        UiColumn("ttl", "field.ttl"), UiColumn("validationStatus", "field.validation", "status"), domain
      ],
      fields: [
        domainField, UiField("recordType", "field.type", "select", options: domainEnumValues!DnsRecordType, value: "cnameRecord"),
        UiField("hostname", "field.hostname", required: true), UiField("value", "field.value", required: true),
        UiField("ttl", "field.ttl", "number", value: "3600"),
        UiField("validationStatus", "field.validation", "select", options: domainEnumValues!DnsValidationStatus)
      ],
      actions: [UiAction("CheckDnsRecord", "ui.checkDns", "circle-check")],
      facts: [UiColumn("lastValidatedAt", "field.lastValidated", "time")]),

    // ── certificates and keys ───────────────────────────────────────────
    UiResource("certificates", "Certificates", "certificate", "certificate", "security", "certificate", readScope, writeScope,
      filter: "status", filterValues: domainEnumValues!CertificateStatus,
      columns: [
        UiColumn("name", "field.name", sub: "subjectDn"), status, UiColumn("activatedDomains", "field.activatedDomains", "texts"),
        validTo, UiColumn("daysRemaining", "field.daysRemaining")
      ],
      fields: [
        UiField("name", "field.name"), UiField("keyId", "term.key", "ref", true, true, source: "keys"),
        UiField("type", "field.type", "select", options: domainEnumValues!CertificateType),
        UiField("certificatePem", "field.certificatePem", "code")
      ],
      actions: [
        UiAction("ActivateCertificate", "ui.activate", "player-play", ["pending", "active", "deactivated"], asksDomains: true),
        UiAction("DeactivateCertificate", "ui.deactivate", "player-stop", ["active", "expired"]),
        UiAction("RenewCertificate", "ui.renew", "restore", ["active", "expired", "deactivated"])
      ],
      facts: [UiColumn("subjectDn", "field.subject")] ~ certificateFacts ~ UiColumn("activatedAt", "field.activatedAt", "time")),
    UiResource("keys", "PrivateKeys", "key", "key", "security", "key", readScope, writeScope,
      order: "subject", title: "subject", filter: "status", filterValues: domainEnumValues!KeyStatus,
      columns: [
        UiColumn("subject", "field.subject"), UiColumn("domains", "field.domains", "texts"),
        UiColumn("algorithm", "field.algorithm", "enum"), status, UiColumn("certificateCount", "nav.certificates")
      ],
      fields: [
        UiField("subject", "field.subject", required: true, createOnly: true, hint: "CN=shop.example.com, O=Example"),
        UiField("domains", "field.domains", "list", createOnly: true, hint: "ui.listHint"),
        UiField("algorithm", "field.algorithm", "select", createOnly: true, options: domainEnumValues!KeyAlgorithm),
        UiField("managed", "field.managed", "bool", createOnly: true),
        UiField("status", "field.status", "select", options: domainEnumValues!KeyStatus),
        UiField("publicKeyFingerprint", "field.publicKeyFingerprint"),
        UiField("csrPem", "field.csrPem", "code", hint: "ui.ownKeyHint")
      ],
      facts: [UiColumn("keySize", "field.keySize")], related: [UiRelated("certificates", "keyId", true)]),
    UiResource("tls", "TlsConfigurations", "tls", "tls", "security", "shield-lock", readScope, writeScope,
      columns: [
        UiColumn("name", "field.name", sub: "description"), UiColumn("minProtocolVersion", "field.minProtocolVersion", "enum"),
        UiColumn("maxProtocolVersion", "field.maxProtocolVersion", "enum"), UiColumn("http2Enabled", "HTTP/2", "bool"),
        UiColumn("hstsEnabled", "HSTS", "bool"), UiColumn("domainCount", "nav.domains")
      ],
      fields: [
        name, description,
        UiField("minProtocolVersion", "field.minProtocolVersion", "select", options: domainEnumValues!TlsProtocolVersion, value: "tls1_2"),
        UiField("maxProtocolVersion", "field.maxProtocolVersion", "select", options: domainEnumValues!TlsProtocolVersion, value: "tls1_3"),
        UiField("cipherSuites", "field.cipherSuites", "list", hint: "ui.listHint"),
        UiField("hstsMaxAge", "field.hstsMaxAge", "number", value: "31536000"),
        UiField("http2Enabled", "HTTP/2", "bool", value: "true"), UiField("hstsEnabled", "HSTS", "bool"),
        UiField("hstsIncludeSubDomains", "field.hstsSubDomains", "bool")
      ],
      related: [UiRelated("domains", "tlsConfigurationId", true)]),
    UiResource("trusted", "TrustedCertificates", "trusted", "trusted", "security", "shield-check", readScope, writeScope,
      order: "subjectDn", title: "subjectDn", filter: "status", filterValues: domainEnumValues!TrustedCertificateStatus,
      columns: [
        UiColumn("subjectDn", "field.subject"), domain, UiColumn("authMode", "field.clientAuth", "enum"), status, validTo
      ],
      fields: [
        domainField, UiField("authMode", "field.clientAuth", "select", options: domainEnumValues!ClientAuthMode),
        UiField("status", "field.status", "select", options: domainEnumValues!TrustedCertificateStatus),
        UiField("certificatePem", "field.certificatePem", "code", true)
      ],
      facts: certificateFacts),

    // ── administration ──────────────────────────────────────────────────
    UiResource("users", "Users", "user", "user", "admin", "users", adminScope, adminScope,
      order: "id", title: "displayName", localLogin: true,
      columns: [
        UiColumn("id", "field.userName", sub: "displayName"), UiColumn("roles", "nav.roles", "texts"), UiColumn("email", "field.email"),
        UiColumn("locked", "field.locked", "bool"), UiColumn("lastLoginAt", "field.lastLogin", "time")
      ],
      fields: [
        UiField("id", "field.userName", required: true, createOnly: true, hint: "ui.idHint"), UiField("displayName", "field.displayName"),
        UiField("email", "field.email", "email"),
        UiField("language", "field.language", "select", options: supportedLanguages.dup, prefix: "language.", value: "en"),
        UiField("password", "field.password", "password", true, hint: "ui.passwordKeep", optionalOnEdit: true),
        UiField("roles", "nav.roles", "refs", true, source: "roles"), UiField("locked", "field.locked", "bool")
      ],
      actions: [UiAction("UnlockUser", "ui.unlock", "lock-open", onlyIf: ["locked", "temporarilyLocked"])],
      facts: [UiColumn("temporarilyLocked", "field.temporarilyLocked", "bool"), UiColumn("failedLogins", "field.failedLogins")]),
    UiResource("roles", "Roles", "role", "role", "admin", "id-badge-2", adminScope, adminScope, localLogin: true, locked: "builtIn",
      columns: [
        UiColumn("name", "field.name", sub: "description"), UiColumn("scopes", "field.scopes", "scopes"),
        UiColumn("builtIn", "field.builtIn", "bool"), UiColumn("userCount", "nav.users")
      ],
      fields: [
        UiField("id", "field.id", required: true, createOnly: true, hint: "ui.idHint"), name, description,
        UiField("scopes", "field.scopes", "multi", true, options: knownScopes, prefix: "scope.")
      ]),
    UiResource("tenants", "Tenants", "tenant", "tenant", "admin", "building", adminScope, adminScope, providerOnly: true,
      filter: "status", filterValues: domainEnumValues!TenantStatus, confirmDelete: "ui.confirmTenant",
      columns: [
        UiColumn("name", "field.name", sub: "id"), UiColumn("plan", "field.plan", "enum"), status,
        UiColumn("domainCount", "nav.domains", "of", second: "domainQuota"), UiColumn("userCount", "nav.users", "of", second: "userQuota")
      ],
      fields: [
        UiField("id", "field.id", required: true, createOnly: true, hint: "ui.idHint"), name, description,
        UiField("plan", "field.plan", "select", options: domainEnumValues!TenantPlan, value: "standard"),
        UiField("status", "field.status", "select", options: domainEnumValues!TenantStatus),
        UiField("contactEmail", "field.contactEmail", "email"),
        UiField("maxDomains", "field.maxDomains", "number", hint: "ui.planHint"),
        UiField("maxCertificates", "field.maxCertificates", "number", hint: "ui.planHint"),
        UiField("maxUsers", "field.maxUsers", "number", hint: "ui.planHint"),
        UiField("adminUser", "field.adminUser", createOnly: true, value: "admin"),
        UiField("adminPassword", "field.adminPassword", "password", true, true)
      ]),
    UiResource("audit", "LogEntries", "log", "logEntry", "admin", "history", adminScope, adminScope,
      order: "createdAt", descending: true, title: "message", filter: "severity", filterLabel: "field.severity",
      filterValues: domainEnumValues!LogSeverity, noCreate: true, noEdit: true, noDelete: true,
      columns: [
        UiColumn("createdAt", "field.created", "time"), UiColumn("severity", "field.severity", "status"),
        UiColumn("category", "field.category", "enum"), UiColumn("eventType", "field.event"), UiColumn("actor", "term.user"),
        UiColumn("message", "field.message")
      ],
      facts: [UiColumn("details", "field.details")]),
  ];
}

/// The catalogue fits the service model and the texts.
unittest {
  import std.ascii : isLower;

  auto model = customDomainModel();
  void text(string key) {
    if (key.canFind('.') && key[0].isLower && !key.canFind("example") && !key.canFind("ondemand"))
      assert(hasMessage(key), key);
  }

  foreach (r; uiResources) {
    auto set = model.find(r.set);
    assert(set !is null, r.set);
    text("nav." ~ r.key);
    text("help." ~ r.key);
    text("term." ~ r.term);
    text("group." ~ r.group);
    bool known(string property) {
      return property == "id" || set.properties.any!(p => p.name == property);
    }

    foreach (c; r.columns ~ r.facts) {
      assert(known(c.name) && (c.sub.length == 0 || known(c.sub)) && (c.second.length == 0 || known(c.second)), r.key ~ "." ~ c.name);
      assert(c.target.length == 0 || uiResource(c.target) !is null, c.target);
      text(c.label);
    }
    foreach (f; r.fields) {
      assert(known(f.name), r.key ~ "." ~ f.name);
      text(f.label);
      text(f.hint);
    }
    foreach (a; r.actions) {
      assert(model.findAction(a.name) !is null, a.name);
      text(a.label);
    }
    foreach (o; r.related)
      assert(uiResource(o.key) !is null);
    assert(known(r.order) && known(r.title) && (r.filter.length == 0 || known(r.filter)));
  }
}
