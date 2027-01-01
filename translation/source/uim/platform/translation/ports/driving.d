/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The complete set of driving ports — what every adapter (web, REST, OData,
/// command line, workers) is allowed to call.
module uim.platform.translation.ports.driving;

import uim.platform.translation.application.dtos;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

struct TranslationPorts {
  IManageProjects projects;
  IManageProjectTexts texts;
  IManageGlossary glossary;
  IManageJobs jobs;
  IManageProjectFiles files;
  IManageCompanyMltrs mltrs;
  ITranslateSoftware software;
  ITranslate translate;
  ITranslationCatalog catalog;
  ITranslationStatistics statistics;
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
