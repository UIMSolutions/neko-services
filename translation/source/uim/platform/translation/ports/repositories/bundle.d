/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// All repositories (passed to the interactors as one bundle).
module uim.platform.translation.ports.repositories.bundle;

import uim.platform.translation.application.dtos;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

struct TranslationRepositories {
  ITranslationProjectRepository projects;
  IProjectTextRepository texts;
  IGlossaryRepository glossary;
  IProjectFileRepository files;
  IEntityRepository!(CompanyMltr, CompanyMltrId) mltrs;
  IMltrFileRepository mltrFiles;
  ITranslationJobRepository jobs;
  ITenantEntryRepository tenants;
  IRoleRepository roles;
  IUserAccountRepository users;
  ILogEntryRepository logs;
  IEntityRepository!(TenantSettings, TenantSettingsId) settings;

  /// The settings of a tenant, empty if it has none.
  TenantSettings settingsOf(TenantId t) {
    return settings.findById(t, TenantSettingsId(settingsId));
  }
}
