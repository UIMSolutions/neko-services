/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The one table that the SQL storages use. The tenant is part of the primary key.
module neko.services.auditlog.persistence.storages.sql_schema;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.persistence;

@safe:

enum string[] documentSchema = [
  "CREATE TABLE IF NOT EXISTS auditlog_documents (
    tenant TEXT NOT NULL,
    collection TEXT NOT NULL,
    id TEXT NOT NULL,
    ts BIGINT NOT NULL,
    kind TEXT NOT NULL,
    body TEXT NOT NULL,
    PRIMARY KEY (tenant, collection, id))",
  "CREATE INDEX IF NOT EXISTS auditlog_documents_time ON auditlog_documents (tenant, collection, ts)",
];

/// WHERE clause and its parameters for a filter. `mark` renders the n-th placeholder.
struct SqlFilter {
  string where;
  string[] parameters;
  size_t[] numeric; /// indexes of parameters that are numbers

  static SqlFilter of(string tenant, string collection, DocumentQuery filter, string delegate(size_t) @safe mark) {
    SqlFilter f;
    string next(string value) {
      f.parameters ~= value;
      return mark(f.parameters.length);
    }

    string number(long value) {
      f.numeric ~= f.parameters.length;
      return next(value.to!string);
    }

    f.where = " WHERE tenant = " ~ next(tenant) ~ " AND collection = " ~ next(collection);
    if (filter.from > 0)
      f.where ~= " AND ts >= " ~ number(filter.from);
    if (filter.to > 0)
      f.where ~= " AND ts <= " ~ number(filter.to);
    if (filter.kinds.length)
      f.where ~= " AND kind IN (" ~ filter.kinds.map!(k => next(k)).join(", ") ~ ")";
    return f;
  }
}

/// ORDER BY and paging. The values are numbers, never text from outside.
string sqlPage(DocumentQuery filter, string unlimited) {
  auto sql = " ORDER BY ts DESC, id";
  if (filter.limit > 0 || filter.offset > 0)
    sql ~= " LIMIT " ~ (filter.limit > 0 ? filter.limit.to!string : unlimited) ~ " OFFSET " ~ filter.offset.to!string;
  return sql;
}
