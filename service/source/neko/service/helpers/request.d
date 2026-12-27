module neko.service.helpers.request;

import neko.service;

mixin(ShowModule!());

@safe:
TenantId tenantFromRequest(scope HTTPServerRequest req) {
    return serviceIdFromText!TenantId("default");
}