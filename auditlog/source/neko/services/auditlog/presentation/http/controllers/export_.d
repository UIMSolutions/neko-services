/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.presentation.http.controllers.export_;
// 
// 
// import neko.services.auditlog.application.usecases.manage.exports;

// import neko.services.auditlog.domain.entities.export_job;
import neko.services.auditlog;

mixin(ShowModule!());

@safe:
class ExportController : ManageHttpController {
  protected IManageExportsUseCase useCase;

  this(IManageExportsUseCase useCase) {
    this.useCase = useCase;
  }

  override void registerRoutes(URLRouter router) {
    super.registerRoutes(router);

    router.post("/api/v1/exports", &handleCreate);
    router.get("/api/v1/exports/:id/download", &handleDownload);
    router.get("/api/v1/exports", &handleList);
    router.get("/api/v1/exports/*", &handleGet);
    router.delete_("/api/v1/exports/*", &handleDelete);
  }

  /// GET /api/v1/exports/:id/download — the rendered export file (JSON or CSV).
  void handleDownload(HTTPServerRequest req, HTTPServerResponse res) {
    auto tenantId = TenantId(req.headers.get("X-Tenant-Id", "default"));
    auto id = ExportJobId(req.params.get("id", ""));
    auto job = useCase.getExport(tenantId, id);
    if (job.isNull) {
      res.writeBody(`{"error":"Export job not found"}`, 404, "application/json");
      return;
    }
    auto content = useCase.renderExport(tenantId, id);
    auto isCsv = job.format_ == ExportFormat.csv;
    res.headers["Content-Disposition"] = "attachment; filename=\"auditlog-" ~ id.value ~ (isCsv ? ".csv" : ".json") ~ "\"";
    res.writeBody(content, 200, isCsv ? "text/csv; charset=utf-8" : "application/json");
  }

  override protected Json listHandler(HTTPServerRequest req) {
    auto precheck = super.listHandler(req);
    if (precheck.hasError)
      return precheck;

    auto tenantId = precheck.tenantId;

    auto jobs = useCase.listExports(tenantId);
    auto list = jobs.map!(item => item.toJson()).array.toJson;

    auto responseData = Json.emptyObject
      .set("count", list.length)
      .set("resources", list);
    return successResponse("Export job list retrieved successfully", "Retrieved", 200, responseData);
  }

  override protected Json createHandler(HTTPServerRequest req) {
    auto precheck = super.createHandler(req);
    if (precheck.hasError)
      return precheck;

    auto tenantId = precheck.tenantId;
    auto data = precheck.data;

    CreateExportJobRequest jobRequest = CreateExportJobRequest();
    jobRequest.tenantId = tenantId;
    jobRequest.requestedBy = data.getString("requestedBy");
    jobRequest.timeFrom = jsonLong(data, "timeFrom");
    jobRequest.timeTo = jsonLong(data, "timeTo");

    auto fmtStr = data.getString("format");
    jobRequest.format_ = fmtStr == "csv"
      ? ExportFormat.csv : ExportFormat.json;

    // Parse category filter
    auto cats = data.getStrings("categories");
    foreach (c; cats)
      jobRequest.categories ~= toAuditCategory(c);

    auto result = useCase.createExport(jobRequest);
    if (result.hasError)
      return errorResponse(result.message, 400);

    auto responseData = Json.emptyObject.set("id", result.id);
    return successResponse("Export job created successfully", 201, responseData);
  }

  override protected Json getHandler(HTTPServerRequest req) {
    auto precheck = super.getHandler(req);
    if (precheck.hasError)
      return precheck;

    auto tenantId = precheck.tenantId;
    auto id = ExportJobId(precheck.id);
    if (id.isNull)
      return errorResponse("Invalid export job ID", 400);

    auto item = useCase.getExport(tenantId, id);
    if (item.isNull)
      return errorResponse("Scan job not found", 404);

    auto responseData = item.toJson();
    return successResponse("Export job retrieved successfully", 200, responseData);
  }

  override protected Json deleteHandler(HTTPServerRequest req) {
    auto precheck = super.deleteHandler(req);
    if (precheck.hasError)
      return precheck;

    auto tenantId = precheck.tenantId;
    auto id = ExportJobId(precheck.id);
    if (id.isNull)
      return errorResponse("Invalid export job ID", 400);

    auto result = useCase.deleteExport(tenantId, id);
    if (result.hasError)
      return errorResponse(result.message, 400);

    auto responseData = Json.emptyObject.set("id", result.id);
    return successResponse("Export job deleted successfully", 200, responseData);
  }
}
