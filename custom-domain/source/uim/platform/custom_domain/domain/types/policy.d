/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.custom_domain.domain.types.policy;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

/// Business limits and switches of the interactors (from the configuration).
struct CustomDomainPolicy {
  int maxFailedLogins = 5; /// failed logins before a temporary lock
  long lockSeconds = 900; /// duration of the temporary lock
  size_t minPasswordLength = 10;
  long logRetentionDays = 30; /// audit log entries are purged afterwards
  long expiryWarningDays = 30; /// certificates expiring within are reported
  bool singleUser; /// desktop: users and roles are neither backed up nor restored
  string defaultLanguage = fallbackLanguage; /// of new users
  string providerTenant = "default"; /// the tenant that holds the tenant registry
}

/// Actor of the worker and of the start-up.
enum string systemActor = "system";
