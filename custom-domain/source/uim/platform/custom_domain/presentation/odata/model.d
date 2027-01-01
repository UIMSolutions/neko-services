/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The EDM model of the service — the single description that drives the
/// OData v4 endpoint ($metadata incl. Fiori UI annotations), the REST
/// adapter.
///
/// Scopes: Read (all reads), Write (domains, keys, certificates, TLS
///         configurations, mappings, DNS records), Admin (users, roles, the
///         audit log and the tenant registry).
module uim.platform.custom_domain.presentation.odata.model;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure.configuration;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

enum string odataNamespace = "uim.customdomain";

ODataServiceModel customDomainModel() {
  auto m = new ODataServiceModel(odataNamespace, "CustomDomainService", "Custom Domain");

  m.entitySet("Domains", "Domain").tenantAware()
    .property("domainName", Edm.string_, "Domain Name", false)
    .property("status", Edm.string_, "Status")
    .property("environment", Edm.string_, "Environment")
    .property("organizationId", Edm.string_, "Organization")
    .property("spaceId", Edm.string_, "Space")
    .property("activeCertificateId", Edm.string_, "Certificate")
    .property("certificateName", Edm.string_, "Certificate Name")
    .property("tlsConfigurationId", Edm.string_, "TLS Configuration")
    .property("tlsConfigurationName", Edm.string_, "TLS Configuration Name")
    .property("isShared", Edm.boolean, "Shared")
    .property("sharedWithOrgs", Edm.string_, "Shared With")
    .property("clientAuthEnabled", Edm.boolean, "Client Authentication")
    .property("mappingCount", Edm.int32, "Mappings")
    .computed("status", "activeCertificateId", "certificateName", "tlsConfigurationName", "mappingCount")
    .immutableProps("domainName")
    .writable()
    .titled("Custom Domain", "Custom Domains", "domainName", "environment")
    .columns("domainName", "status", "environment", "certificateName", "mappingCount")
    .filters("status", "environment", "isShared")
    .scopes(readScope, writeScope);

  listed(m.entitySet("PrivateKeys", "PrivateKey").tenantAware(), "domains", "Domains")
    .property("subject", Edm.string_, "Subject", false)
    .property("algorithm", Edm.string_, "Algorithm")
    .property("status", Edm.string_, "Status")
    .property("keySize", Edm.int32, "Key Size")
    .property("csrPem", Edm.string_, "Signing Request (PEM)")
    .property("publicKeyFingerprint", Edm.string_, "Public Key Fingerprint")
    .property("managed", Edm.boolean, "Private Key Kept by the Service")
    .property("certificateCount", Edm.int32, "Certificates")
    .computed("keySize", "certificateCount")
    .immutableProps("subject", "domains", "algorithm", "managed")
    .writable()
    .titled("Key Pair", "Key Pairs", "subject", "algorithm")
    .columns("subject", "domainsText", "algorithm", "status")
    .filters("algorithm", "status")
    .scopes(readScope, writeScope);

  listed(m.entitySet("Certificates", "Certificate").tenantAware(), "activatedDomains", "Active on")
    .property("name", Edm.string_, "Name")
    .property("keyId", Edm.string_, "Key Pair", false)
    .property("keySubject", Edm.string_, "Key Subject")
    .property("type", Edm.string_, "Type")
    .property("status", Edm.string_, "Status")
    .property("certificatePem", Edm.string_, "Certificate Chain (PEM)")
    .property("subjectDn", Edm.string_, "Subject")
    .property("issuerDn", Edm.string_, "Issuer")
    .property("serialNumber", Edm.string_, "Serial Number")
    .property("fingerprint", Edm.string_, "Fingerprint (SHA-256)")
    .property("validFrom", Edm.dateTimeOffset, "Valid From")
    .property("validTo", Edm.dateTimeOffset, "Valid To")
    .property("daysRemaining", Edm.int32, "Days Remaining")
    .property("activatedAt", Edm.dateTimeOffset, "Activated At")
    .computed("keySubject", "status", "subjectDn", "issuerDn", "serialNumber", "fingerprint", "validFrom", "validTo", "daysRemaining", "activatedAt", "activatedDomains")
    .immutableProps("keyId")
    .writable()
    .titled("Certificate", "Certificates", "name", "subjectDn")
    .columns("name", "status", "activatedDomainsText", "validTo", "daysRemaining")
    .filters("status", "type", "keyId")
    .scopes(readScope, writeScope);

  listed(m.entitySet("TlsConfigurations", "TlsConfiguration").tenantAware(), "cipherSuites", "Cipher Suites")
    .property("name", Edm.string_, "Name", false)
    .property("description", Edm.string_, "Description")
    .property("minProtocolVersion", Edm.string_, "Oldest Protocol")
    .property("maxProtocolVersion", Edm.string_, "Newest Protocol")
    .property("http2Enabled", Edm.boolean, "HTTP/2")
    .property("hstsEnabled", Edm.boolean, "HSTS")
    .property("hstsMaxAge", Edm.int32, "HSTS Max. Age (s)")
    .property("hstsIncludeSubDomains", Edm.boolean, "HSTS Incl. Sub Domains")
    .property("domainCount", Edm.int32, "Domains")
    .computed("domainCount")
    .writable()
    .titled("TLS Configuration", "TLS Configurations", "name", "description")
    .columns("name", "minProtocolVersion", "maxProtocolVersion", "http2Enabled", "hstsEnabled")
    .filters("minProtocolVersion")
    .scopes(readScope, writeScope);

  m.entitySet("Mappings", "Mapping").tenantAware()
    .property("customDomainId", Edm.string_, "Custom Domain", false)
    .property("domainName", Edm.string_, "Domain Name")
    .property("customRoute", Edm.string_, "Custom Route", false)
    .property("standardRoute", Edm.string_, "Standard Route", false)
    .property("mappingType", Edm.string_, "Type")
    .property("status", Edm.string_, "Status")
    .property("applicationName", Edm.string_, "Application")
    .property("organizationId", Edm.string_, "Organization")
    .property("spaceId", Edm.string_, "Space")
    .computed("domainName")
    .immutableProps("customDomainId")
    .writable()
    .titled("Route Mapping", "Route Mappings", "customRoute", "standardRoute")
    .columns("customRoute", "standardRoute", "applicationName", "status")
    .filters("status", "customDomainId", "mappingType")
    .scopes(readScope, writeScope);

  m.entitySet("TrustedCertificates", "TrustedCertificate").tenantAware()
    .property("customDomainId", Edm.string_, "Custom Domain", false)
    .property("domainName", Edm.string_, "Domain Name")
    .property("certificatePem", Edm.string_, "Certificate (PEM)", false)
    .property("subjectDn", Edm.string_, "Subject")
    .property("issuerDn", Edm.string_, "Issuer")
    .property("serialNumber", Edm.string_, "Serial Number")
    .property("fingerprint", Edm.string_, "Fingerprint (SHA-256)")
    .property("status", Edm.string_, "Status")
    .property("authMode", Edm.string_, "Client Authentication")
    .property("validFrom", Edm.dateTimeOffset, "Valid From")
    .property("validTo", Edm.dateTimeOffset, "Valid To")
    .computed("domainName", "subjectDn", "issuerDn", "serialNumber", "fingerprint", "validFrom", "validTo")
    .immutableProps("customDomainId")
    .writable()
    .titled("Trusted Certificate", "Trusted Certificates", "subjectDn", "domainName")
    .columns("subjectDn", "domainName", "authMode", "status", "validTo")
    .filters("status", "customDomainId", "authMode")
    .scopes(readScope, writeScope);

  m.entitySet("DnsRecords", "DnsRecord").tenantAware()
    .property("customDomainId", Edm.string_, "Custom Domain", false)
    .property("domainName", Edm.string_, "Domain Name")
    .property("recordType", Edm.string_, "Type")
    .property("hostname", Edm.string_, "Host Name", false)
    .property("value", Edm.string_, "Value", false)
    .property("ttl", Edm.int32, "TTL (s)")
    .property("validationStatus", Edm.string_, "Validation")
    .property("lastValidatedAt", Edm.dateTimeOffset, "Last Validated")
    .computed("domainName", "lastValidatedAt")
    .immutableProps("customDomainId")
    .writable()
    .titled("DNS Record", "DNS Records", "hostname", "value")
    .columns("hostname", "recordType", "value", "ttl", "validationStatus")
    .filters("recordType", "validationStatus", "customDomainId")
    .scopes(readScope, writeScope);

  m.singletonSet("Statistics", "Statistic")
    .keyed("tenantId")
    .property("tenantId", Edm.string_, "Tenant", false)
    .property("domains", Edm.int32, "Domains")
    .property("activeDomains", Edm.int32, "Active Domains")
    .property("certificates", Edm.int32, "Certificates")
    .property("activeCertificates", Edm.int32, "Active Certificates")
    .property("expiringCertificates", Edm.int32, "Expiring Certificates")
    .property("expiredCertificates", Edm.int32, "Expired Certificates")
    .property("keys", Edm.int32, "Keys")
    .property("tlsConfigurations", Edm.int32, "Tls Configurations")
    .property("mappings", Edm.int32, "Mappings")
    .property("activeMappings", Edm.int32, "Active Mappings")
    .property("trustedCertificates", Edm.int32, "Trusted Certificates")
    .property("dnsRecords", Edm.int32, "Dns Records")
    .property("unverifiedDnsRecords", Edm.int32, "Unverified Dns Records")
    .property("domainQuota", Edm.int32, "Domain Quota")
    .property("certificateQuota", Edm.int32, "Certificate Quota")
    .property("overallHealth", Edm.string_, "Overall Health")
    .titled("Statistic", "Statistics", "tenantId")
    .scopes(readScope, "");

  m.action("ActivateDomain", "Domain")
    .parameter("id", Edm.string_, false)
    .labelled("Activate the domain")
    .requires(writeScope);
  m.action("DeactivateDomain", "Domain")
    .parameter("id", Edm.string_, false)
    .labelled("Deactivate the domain")
    .requires(writeScope);
  m.action("ActivateCertificate", "Certificate")
    .parameter("id", Edm.string_, false)
    .parameter("domains", Edm.string_)
    .labelled("Use the certificate for domains (names separated by commas)")
    .requires(writeScope);
  m.action("DeactivateCertificate", "Certificate")
    .parameter("id", Edm.string_, false)
    .labelled("Remove the certificate from its domains")
    .requires(writeScope);

  m.action("RenewCertificate", "Certificate")
    .parameter("id", Edm.string_, false)
    .labelled("Create a successor with a new key pair; returns the successor")
    .requires(writeScope);
  m.action("CheckDnsRecord", "DnsRecord")
    .parameter("id", Edm.string_, false)
    .labelled("Compare the record with the DNS")
    .requires(writeScope);

  m.complexType("DemoDataResult")
    .property("domains", Edm.int32, "Domains")
    .property("certificates", Edm.int32, "Certificates")
    .property("mappings", Edm.int32, "Mappings")
    .property("dnsRecords", Edm.int32, "DNS Records");
  m.action("SeedDemoData", "DemoDataResult")
    .labelled("Create demo domains, a certificate, a mapping and DNS records in an empty tenant")
    .requires(writeScope);

  administrationModel(m);
  return m;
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
    .property("maxDomains", Edm.int32, "Max. Domains")
    .property("maxCertificates", Edm.int32, "Max. Certificates")
    .property("maxUsers", Edm.int32, "Max. Users")
    .property("domainQuota", Edm.int32, "Domain Quota")
    .property("certificateQuota", Edm.int32, "Certificate Quota")
    .property("userQuota", Edm.int32, "User Quota")
    .property("domainCount", Edm.int32, "Domains")
    .property("userCount", Edm.int32, "Users")
    .computed("domainQuota", "certificateQuota", "userQuota", "domainCount", "userCount")
    .writable()
    .titled("Tenant", "Tenants", "name", "id")
    .columns("id", "name", "plan", "status", "domainCount", "userCount")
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
    .property("expiryWarningDays", Edm.int32, "Warn Before Expiry (Days)")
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
  auto m = customDomainModel();
  m.validate();
  assert(m.find("Domains") !is null && m.find("Statistics").singleton);
  assert(m.findAction("ActivateCertificate") !is null && !m.find("LogEntries").updatable);
}
