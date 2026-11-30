/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.application.usecases.ingestion;

import std.conv : to;
import std.string : strip;
import neko.services.logging.domain;
import neko.services.logging.application.dtos;
import neko.services.logging.ports;

@safe:

class LogIngestionService : ILogIngestionUseCase {
  private ILogEntryRepository logs;
  private IPipelineRepository pipelines;
  private ILogStreamRepository streams;
  private IAlertUseCase alerts;
  private size_t maxBatchSize;

  this(ILogEntryRepository logs, IPipelineRepository pipelines, ILogStreamRepository streams,
      IAlertUseCase alerts, size_t maxBatchSize = 1000) {
    this.logs = logs;
    this.pipelines = pipelines;
    this.streams = streams;
    this.alerts = alerts;
    this.maxBatchSize = maxBatchSize;
  }

  /// Returns the stored entry; `id` is empty if a pipeline dropped it.
  LogEntry ingest(const Principal principal, IngestLogRequest request) {
    principal.require(Scope.ingest);
    auto now = nowMillis();

    LogEntry entry;
    entry.id = LogEntryId(newId());
    entry.tenantId = principal.tenantId;
    entry.createdAt = now;
    entry.updatedAt = now;
    entry.createdBy = principal.userId;
    entry.timestamp = request.timestamp > 0 ? request.timestamp : now;
    entry.level = request.level.toLogLevel();
    entry.streamId = LogStreamId(request.streamId.strip);
    entry.source = request.source;
    entry.message = request.message;
    entry.attributes = request.attributes.dup;
    entry.traceId = TraceId(request.traceId);
    entry.spanId = SpanId(request.spanId);
    entry.requestId = request.requestId;
    entry.correlationId = request.correlationId;
    entry.componentName = request.componentName;
    entry.spaceName = request.spaceName;
    entry.orgName = request.orgName;
    entry.resourceType = request.resourceType;
    entry.resourceId = request.resourceId;
    entry.tags = request.tags.dup;

    if (request.pipelineId.strip.length > 0) {
      Pipeline pipeline;
      if (!pipelines.tryFind(principal.tenantId, request.pipelineId.strip, pipeline))
        throw new ValidationException("Unknown pipeline '" ~ request.pipelineId ~ "'");
      if (!pipeline.isActive)
        throw new ValidationException("Pipeline '" ~ pipeline.name ~ "' is not active");
      bool keep = PipelineProcessorService.apply(entry, pipeline);
      if (keep)
        pipeline.processedCount++;
      else
        pipeline.droppedCount++;
      pipelines.save(pipeline);
      if (!keep) {
        entry.id = LogEntryId.init;
        return entry;
      }
    }

    if (!entry.streamId.isEmpty) {
      LogStream stream;
      if (!streams.tryFind(principal.tenantId, entry.streamId.value, stream))
        throw new ValidationException("Unknown log stream '" ~ entry.streamId.value ~ "'");
      if (!stream.isActive)
        throw new ValidationException("Log stream '" ~ stream.name ~ "' is not active");
    }

    ensureValid(entry);
    logs.append(entry);
    alerts.evaluate(entry);
    return entry;
  }

  BatchResult ingestBatch(const Principal principal, IngestLogRequest[] requests) {
    principal.require(Scope.ingest);
    if (requests.length > maxBatchSize)
      throw new ValidationException("A batch may contain at most " ~ maxBatchSize.to!string ~ " entries");

    BatchResult result;
    foreach (i, request; requests) {
      try {
        auto entry = ingest(principal, request);
        if (entry.id.isEmpty)
          result.dropped++;
        else {
          result.accepted++;
          result.ids ~= entry.id.value;
        }
      } catch (ValidationException e) {
        result.rejected++;
        result.errors ~= "[" ~ i.to!string ~ "] " ~ e.msg;
      }
    }
    return result;
  }
}

class LogSearchService : ILogSearchUseCase {
  private ILogEntryRepository logs;

  this(ILogEntryRepository logs) {
    this.logs = logs;
  }

  Page!LogEntry search(const Principal principal, LogQuery query) {
    principal.require(Scope.read);
    if (query.limit == 0 || query.limit > 1000)
      query.limit = query.limit == 0 ? 100 : 1000;
    return logs.query(principal.tenantId, query);
  }

  LogEntry get(const Principal principal, string id) {
    principal.require(Scope.read);
    LogEntry entry;
    if (!logs.tryFind(principal.tenantId, id, entry))
      throw new NotFoundException("Log entry", id);
    return entry;
  }
}
