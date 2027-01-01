/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.persistence.storages.libpq;

import core.sys.posix.dlfcn : dlopen, dlsym, RTLD_NOW;
import core.sys.posix.unistd : dup;
import std.string : fromStringz, toStringz;
import vibe.core.core : createFileDescriptorEvent, FileDescriptorEvent;
import core.time : seconds;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.persistence;

@safe:

/// The few libpq functions the PostgreSQL storage needs. The library is loaded
/// when the first connection opens, so nothing else depends on it.
/// (dpq2 and vibe-d-postgresql pin vibe-serialization 1.0, which vibe-d 0.10.7 excludes.)
private extern (C) nothrow {
  alias Conn = void*;
  alias Result = void*;
  __gshared Conn function(const char*) PQconnectdb;
  __gshared int function(Conn) PQstatus;
  __gshared char* function(Conn) PQerrorMessage;
  __gshared void function(Conn) PQfinish;
  __gshared int function(Conn) PQsocket;
  __gshared int function(Conn, const char*, int, const uint*, const char**, const int*, const int*, int) PQsendQueryParams;
  __gshared int function(Conn) PQconsumeInput;
  __gshared int function(Conn) PQisBusy;
  __gshared int function(Conn) PQflush;
  __gshared Result function(Conn) PQgetResult;
  __gshared int function(Result) PQresultStatus;
  __gshared char* function(Result) PQresultErrorMessage;
  __gshared int function(Result) PQntuples;
  __gshared int function(Result) PQnfields;
  __gshared char* function(Result, int, int) PQgetvalue;
  __gshared char* function(Result) PQcmdTuples;
  __gshared void function(Result) PQclear;
}

private void loadLibrary() @trusted {
  if (PQclear !is null)
    return;
  auto lib = dlopen("libpq.so.5", RTLD_NOW);
  if (lib is null)
    throw new AuditLogException("Storage 'postgres' needs libpq.so.5 (package libpq5)");
  static foreach (name; ["PQconnectdb", "PQstatus", "PQerrorMessage", "PQfinish", "PQsocket", "PQsendQueryParams",
      "PQconsumeInput", "PQisBusy", "PQflush", "PQgetResult", "PQresultStatus", "PQresultErrorMessage",
      "PQntuples", "PQnfields", "PQgetvalue", "PQcmdTuples", "PQclear"]) {
    mixin(name ~ " = cast(typeof(" ~ name ~ ")) dlsym(lib, \"" ~ name ~ "\");");
    mixin("if (" ~ name ~ " is null) throw new AuditLogException(\"libpq lacks " ~ name ~ "\");");
  }
}

/// Result of one statement.
struct PqResult {
  string[][] rows;
  size_t affected;
}

/// One connection. Waiting for the server suspends the fiber, not the thread.
final class PqConnection {
  private Conn conn;
  private FileDescriptorEvent ready;

  this(string url) @trusted {
    loadLibrary();
    conn = PQconnectdb(url.toStringz);
    if (PQstatus(conn) != 0) {
      auto reason = PQerrorMessage(conn).fromStringz.idup.strip;
      PQfinish(conn);
      conn = null;
      throw new AuditLogException("PostgreSQL: " ~ reason);
    }
    // The event owns and closes its descriptor, so it gets a copy
    ready = createFileDescriptorEvent(dup(PQsocket(conn)), FileDescriptorEvent.Trigger.read);
  }

  bool isUsable() @trusted {
    return conn !is null && PQstatus(conn) == 0;
  }

  void close() @trusted {
    if (conn is null)
      return;
    ready = FileDescriptorEvent.init;
    PQfinish(conn);
    conn = null;
  }

  PqResult run(string sql, string[] parameters = null) @trusted {
    const(char)*[] values;
    foreach (p; parameters)
      values ~= p.toStringz;
    if (!PQsendQueryParams(conn, sql.toStringz, cast(int) values.length, null, values.ptr, null, null, 0))
      fail(PQerrorMessage(conn).fromStringz.idup);
    while (PQflush(conn) == 1)
      waitForServer();

    PqResult result;
    string error;
    for (;;) {
      while (PQisBusy(conn)) {
        waitForServer();
      }
      auto r = PQgetResult(conn);
      if (r is null)
        break;
      scope (exit)
        PQclear(r);
      auto status = PQresultStatus(r);
      if (status == 2) { // PGRES_TUPLES_OK
        foreach (row; 0 .. PQntuples(r)) {
          string[] cells;
          foreach (col; 0 .. PQnfields(r))
            cells ~= PQgetvalue(r, row, col).fromStringz.idup;
          result.rows ~= cells;
        }
      } else if (status == 1) { // PGRES_COMMAND_OK
        auto n = PQcmdTuples(r).fromStringz;
        if (n.length)
          result.affected = n.to!size_t;
      } else
        error = PQresultErrorMessage(r).fromStringz.idup.strip;
      if (!isUsable)
        break;
    }
    if (error.length || !isUsable)
      fail(error.length ? error : "the connection was lost");
    return result;
  }

  private void waitForServer() @trusted {
    // The timeout guards against a wake-up that came before we started waiting
    if (!PQconsumeInput(conn))
      fail(PQerrorMessage(conn).fromStringz.idup);
    if (PQisBusy(conn) || PQflush(conn) == 1) {
      ready.wait(1.seconds, FileDescriptorEvent.Trigger.read);
      if (!PQconsumeInput(conn))
        fail(PQerrorMessage(conn).fromStringz.idup);
    }
  }

  private static void fail(string reason) {
    throw new AuditLogException("PostgreSQL: " ~ reason.strip);
  }
}
