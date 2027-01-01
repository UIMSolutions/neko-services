/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The complete set of driving ports — what every adapter (REST, OData,
/// workers) is allowed to call.
module uim.platform.custom_domain.ports.driving;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

struct CustomDomainPorts {
  IManageCustomDomains domains;
  IManagePrivateKeys keys;
  IManageCertificates certificates;
  IManageTlsConfigurations tlsConfigurations;
  IManageDomainMappings mappings;
  IManageTrustedCertificates trustedCertificates;
  IManageDnsRecords dnsRecords;
  IDeliverCertificates delivery;
  ICustomDomainStatistics statistics;

  // administration and header of the UI
  IAuthenticate authentication;
  IManageUsers users;
  IManageRoles roles;
  IManageTenants tenants;
  IAuditLog auditLog;
  IManageBackups backups;
  IExchangeData exchange;
  INotifications notifications;
  ISearch search;
  IDemoData demoData;
  IManageSettings settings;

  // operation
  ICheckHealth health;
}
