/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The own settings of a tenant.
module uim.platform.translation.application.usecases.settings;

import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

class ManageSettingsUseCase : TranslationInteractor, IManageSettings {
  this(TranslationRepositories repos, IClock clock, IAuditTrail audit, ITranslationUnitOfWork unitOfWork, TranslationPolicy policy) {
    super(repos, clock, audit, unitOfWork, policy);
  }

  TenantSettings get(TenantId t, const Caller caller) {
    caller.require(readScope);
    return repos.settingsOf(t);
  }

  TenantSettings update(TenantId t, const Changes!TenantSettingsInput changes, const Caller caller) {
    caller.require(adminScope);
    auto s = repos.settingsOf(t);
    if (s.isNull)
      stampCreated!(TenantSettings, TenantSettingsId)(s, t, caller.user, settingsId, now);
    auto input = TenantSettingsInput(s.defaultLanguage, s.defaultProvider, s.logRetentionDays);
    changes.applyTo(input);
    s.defaultLanguage = input.defaultLanguage.strip.toLower;
    s.defaultProvider = input.defaultProvider.strip;
    s.logRetentionDays = input.logRetentionDays;
    s.validate();
    stampUpdated(s, caller.user, now);
    repos.settings.save(s);
    emit("settings.updated", t, caller.user, "", ["fields": changes.fields.join(",")]);
    return s;
  }
}
