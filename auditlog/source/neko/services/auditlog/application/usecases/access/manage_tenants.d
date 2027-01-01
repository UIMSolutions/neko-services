/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.application.usecases.access.manage_tenants;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application;

@safe:

class ManageTenantsUseCase : IManageTenantsUseCase {
  protected IAuditTenantRepository tenants;
  protected IAuthenticateUseCase authenticate;
  protected string platformTenant;

  this(IAuditTenantRepository tenants, IAuthenticateUseCase authenticate, string platformTenant) {
    this.tenants = tenants;
    this.authenticate = authenticate;
    this.platformTenant = platformTenant;
  }

  TenantInfo[] listTenants(const Caller caller) {
    caller.require(Permission.tenantsManage);
    return tenants.all.map!(t => TenantInfo(t.id.idText, t.name, t.active)).array;
  }

  TenantInfo createTenant(const Caller caller, CreateTenantRequest request) {
    caller.require(Permission.tenantsManage);
    auto key = tenantFromInput(request.id.strip);
    if (!tenants.get(key.idText).isNull)
      throw new RecordConflictException("This tenant exists already");
    if (request.adminUser.strip.length == 0)
      throw new AuditValidationException("The tenant needs a first administrator");
    AccessPolicy.ensurePasswordStrength(request.adminPassword);
    auto tenant = register(key.idText, request.name.strip);
    authenticate.ensureInitialAdmin(key, request.adminUser.strip, request.adminPassword);
    return TenantInfo(tenant.id.idText, tenant.name, tenant.active);
  }

  void setTenantActive(const Caller caller, string key, bool active) {
    caller.require(Permission.tenantsManage);
    auto tenant = tenants.get(key);
    if (tenant.isNull)
      throw new RecordNotFoundException("Tenant not found");
    if (key == platformTenant && !active)
      throw new AuditValidationException("The platform tenant cannot be deactivated");
    tenant.active = active;
    tenants.save(tenant);
  }

  TenantId[] activeTenants() {
    return tenants.all.filter!(t => t.active).map!(t => toId!TenantId(t.id.idText)).array;
  }

  /// Registers a tenant if it is not registered yet.
  AuditTenant register(string key, string name) {
    auto tenant = tenants.get(key);
    if (!tenant.isNull)
      return tenant;
    tenant = AuditTenant(toId!TenantId(systemTenant), toId!AuditTenantId(key));
    tenant.name = name.length ? name : key;
    tenants.save(tenant);
    return tenant;
  }
}
