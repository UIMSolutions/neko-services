/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.ports.repositories.access;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;

@safe:

interface IAuditUserRepository : ITenantRepository!(AuditUser, AuditUserId) {
  AuditUser findByUserName(TenantId tenantId, string userName);
}

interface IAuditRoleRepository : ITenantRepository!(AuditRole, AuditRoleId) {
}

interface IAuditSessionRepository : ITenantRepository!(AuditSession, AuditSessionId) {
}

interface IAuditTenantRepository {
  AuditTenant[] all();
  AuditTenant get(string key);
  void save(AuditTenant tenant);
}
