/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.presentation.http.controllers.config_change;

// import neko.services.auditlog.application.usecases.write.config_change;
import neko.services.auditlog;

mixin(ShowModule!());

@safe:
class ConfigChangeController : HttpController {
  protected IWriteConfigChangeUseCase useCase;

  this(IWriteConfigChangeUseCase useCase) {
    this.useCase = useCase;
  }

  override void registerRoutes(URLRouter router) {
    super.registerRoutes(router);

    router.post("/api/v1/config-changes", &handleWrite);
  }

  protected Json writeHandler(HTTPServerRequest req) {
    auto precheck = super.postHandler(req);
    if (precheck.hasError)
      return precheck;

    auto tenantId = precheck.tenantId;

    auto data = precheck.data;
    auto r = WriteConfigChangeLogRequest();
    r.tenantId = tenantId;
    r.changedBy = data.getString("changedBy");
    r.configType = data.getString("configType");
    r.configObjectId = data.getString("configObjectId");
    r.reason = data.getString("reason");
    r.changes = parseChanges(data);
    
    auto result = useCase.writeChange(r);
    if (result.hasError)
      return errorResponse(result.message, 400);

    auto resp = Json.emptyObject
      .set("id", result.id);

    return successResponse("Config change log entry created successfully", "Created", 201, resp);
  }

  mixin(HandleTemplate!("handleWrite", "writeHandler"));

  private static AuditAttribute[] parseChanges(Json data) {
    AuditAttribute[] result;

    // if (!data.isArray("changes"))
    //   return result;
    foreach (item; data.getArray("changes")) {
      if (item.isObject) {
        AuditAttribute change;
        change.name = item.getString("name");
        change.oldValue = item.getString("oldValue");
        change.newValue = item.getString("newValue");
        result ~= change;
      }
    }
    return result;
  }
}
