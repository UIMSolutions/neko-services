/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The own settings of a tenant. What is not set ("" or 0) follows the
/// configuration of the service.
module uim.platform.translation.domain.entities.tenant_settings;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// Every tenant has at most one record.
enum string settingsId = "settings";

struct TenantSettings {
  mixin TenantEntity!TenantSettingsId;

  string defaultLanguage; /// of new users
  string defaultProvider; /// of requests that name none
  long logRetentionDays; /// audit log entries are purged afterwards

  void validate() const {
    if (defaultLanguage.length && !supportedLanguages.canFind(defaultLanguage))
      throw TranslationException.invalid("error.invalidValue", "@field.defaultLanguage", defaultLanguage, supportedLanguages.join(", "));
    if (defaultProvider.length)
      parseDomainEnum!TranslationProvider(defaultProvider, "defaultProvider");
    within(logRetentionDays, 3650, "@field.logRetentionDays");
  }

  private static void within(long days, long most, string field) {
    if (days < 0 || days > most)
      throw TranslationException.invalid("error.range", field, "0", most.to!string);
  }

  /// The policy of the service with the settings of the tenant.
  TranslationPolicy applyTo(TranslationPolicy policy) const {
    if (defaultProvider.length)
      policy.limits.defaultProvider = parseDomainEnum!TranslationProvider(defaultProvider);
    if (logRetentionDays > 0)
      policy.logRetentionDays = logRetentionDays;
    return policy;
  }
}

///
unittest {
  TenantSettings s;
  TranslationPolicy p;
  s.validate();
  assert(s.applyTo(p) == p);
  s.defaultProvider = TranslationProvider.companyMltr;
  s.validate();
  assert(s.applyTo(p).limits.defaultProvider == TranslationProvider.companyMltr
      && s.applyTo(p).logRetentionDays == p.logRetentionDays);
  s.logRetentionDays = -1;
  assert(failsWith(TranslationErrorKind.invalid, () { s.validate(); }));
  s.logRetentionDays = 0;
  s.defaultProvider = "nobody";
  assert(failsWith(TranslationErrorKind.invalid, () { s.validate(); }));
  s.defaultProvider = "";
  s.defaultLanguage = "xx";
  assert(failsWith(TranslationErrorKind.invalid, () { s.validate(); }));
}
