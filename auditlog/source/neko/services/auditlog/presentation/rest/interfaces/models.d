/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.presentation.rest.interfaces.models;

import std.datetime.systime : SysTime;
import vibe.data.serialization : optional;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;
import neko.services.auditlog.infrastructure.configuration;

@safe:

// Data of the REST API. Times are ISO 8601 in UTC, enumerations are text.

struct Page(T) {
  T[] items;
  size_t totalCount;
}

struct Created {
  string id;
}

struct AttributeRecord {
  string name;
  @optional string oldValue;
  @optional string newValue;
}

struct LoginReply {
  string token;
  string expiresAt;
  CallerInfo user;
}

struct CallerInfo {
  string tenant;
  string userId;
  string userName;
  string displayName;
  string[] permissions;
}

struct LogRecord {
  @optional string id;
  @optional string timestamp;
  @optional string userId;
  @optional string userName;
  @optional string serviceId;
  @optional string serviceName;
  string category;
  @optional string severity = "info";
  @optional string action;
  @optional string outcome = "success";
  @optional string objectType;
  @optional string objectId;
  string message;
  @optional AttributeRecord[] attributes;
  @optional string ipAddress;
  @optional string userAgent;
  @optional string correlationId;
  @optional string originApp;
}

struct SecurityRecord {
  @optional string id;
  @optional string timestamp;
  @optional string auditLogId;
  @optional string userId;
  @optional string userName;
  string eventType;
  @optional string ipAddress;
  @optional string userAgent;
  @optional string clientId;
  @optional string identityProvider;
  @optional string authMethod;
  @optional string outcome = "success";
  @optional string failureReason;
  @optional string riskLevel;
  @optional string correlationId;
}

struct AccessRecord {
  @optional string id;
  @optional string timestamp;
  @optional string auditLogId;
  @optional string accessedBy;
  string dataSubject;
  @optional string dataObjectType;
  @optional string dataObjectId;
  @optional string[] accessedFields;
  @optional string purpose;
  @optional string channel;
}

struct ChangeRecord {
  @optional string id;
  @optional string timestamp;
  @optional string auditLogId;
  @optional string changedBy;
  string configType;
  @optional string configObjectId;
  @optional AttributeRecord[] changes;
  @optional string reason;
}

struct PolicyRecord {
  @optional string id;
  string name;
  @optional string description;
  int retentionDays;
  @optional string[] categories;
  @optional string status = "active";
  @optional bool isDefault;
}

struct RetentionRun {
  int retentionDays;
  size_t removed;
}

struct ConfigRecord {
  @optional string id;
  @optional string name = "Default";
  @optional string status = "enabled";
  @optional bool logDataAccess = true;
  @optional bool logDataModification = true;
  @optional bool logSecurityEvents = true;
  @optional bool logConfigurationChanges = true;
  @optional bool enableDataMasking;
  @optional string[] maskedFields;
  @optional string[] excludedServices;
  @optional string minimumSeverity = "info";
  @optional int rateLimitPerSecond = 8;
}

struct ExportRequest {
  @optional string format_ = "json";
  @optional string[] categories;
  @optional string from;
  @optional string to;
}

struct ExportRecord {
  string id;
  string createdAt;
  string requestedBy;
  string format_;
  string status;
  long totalRecords;
}

struct StatisticsRecord {
  string tenantId;
  size_t totalEntries;
  size_t[string] byCategory;
  size_t[string] bySeverity;
  size_t[string] byOutcome;
  size_t securityEvents;
  size_t failedLogins;
  size_t dataAccessLogs;
  size_t configChanges;
  size_t retentionPolicies;
  size_t exportJobs;
  int retentionDays;
  string lastEntryAt;
}

struct UserRecord {
  @optional string id;
  string userName;
  @optional string displayName;
  @optional string email;
  @optional string password; /// write only
  @optional string[] roles;
  @optional string language;
  @optional bool active = true;
}

struct RoleRecord {
  string name;
  @optional string description;
  string[] permissions;
  @optional bool builtin;
}

struct FileRecord {
  string fileName;
  string mimeType;
  string content;
  size_t records;
}

/// Copies fields of the same name; ids, times and enumerations become text.
To toRecord(To, From)(From from) {
  To to;
  static foreach (i, name; FieldNameTuple!To) {{
    static if (__traits(hasMember, From, name)) {
      alias F = typeof(__traits(getMember, from, name));
      alias T = typeof(To.tupleof[i]);
      auto value = __traits(getMember, from, name);
      static if (is(F == T))
        to.tupleof[i] = value;
      else static if (is(F == SysTime) || (is(F == long) && is(T == string)))
        to.tupleof[i] = timeToText(value);
      else static if (is(F == AuditAttribute[]))
        to.tupleof[i] = value.map!(a => AttributeRecord(a.name, a.oldValue, a.newValue)).array;
      else static if (is(T == string[]))
        to.tupleof[i] = value.map!(v => v.to!string).array;
      else static if (is(F == enum))
        to.tupleof[i] = enumText(value);
      else static if (is(typeof(value.isAssigned)))
        to.tupleof[i] = value.idText;
      else
        static assert(false, "Cannot copy " ~ From.stringof ~ "." ~ name);
    }
  }}
  return to;
}

/// Actions are stored by their value, the other enumerations by name.
string enumText(E)(E value) {
  static if (is(E : string))
    return cast(string) value;
  else
    return value.to!string;
}

/// Reads an enumeration; a wrong value is an error that names the field.
E parseEnum(E)(string text, string field) {
  foreach (m; EnumMembers!E)
    if (enumText(m) == text || m.to!string == text)
      return m;
  throw new AuditValidationException("Invalid value for " ~ field ~ ": " ~ text);
}

/// Reads a time that may be empty.
long parseTime(string text, string field) {
  if (text.length == 0)
    return 0;
  auto time = textToTime(text, -1);
  if (time <= 0)
    throw new AuditValidationException("Invalid value for " ~ field ~ ": " ~ text);
  return time;
}
