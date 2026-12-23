/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Strongly typed identifiers. They serialize as plain strings.
module uim.platform.portal.domain.types.ids;

@safe:

/// An identifier of one kind of aggregate; `kind` keeps ids of different
/// aggregates from being mixed up at compile time.
struct TypedId(string kind) {
  string value;

  bool isNull() const pure nothrow @nogc {
    return value.length == 0;
  }

  string toString() const pure nothrow @nogc {
    return value;
  }

  static TypedId fromString(string s) pure nothrow @nogc {
    return TypedId(s);
  }
}

alias SiteId = TypedId!"site";
alias RoleId = TypedId!"role";
alias UserId = TypedId!"user";
alias FileId = TypedId!"file";

/// A new random identifier (UUID v4).
string newId() @trusted {
  import std.uuid : randomUUID;

  return randomUUID().toString();
}

/// Current time in hnsecs since 0001-01-01 UTC (std.datetime "std time").
long nowStdTime() @trusted {
  import std.datetime.systime : Clock;

  return Clock.currStdTime;
}

///
unittest {
  auto a = SiteId("x");
  assert(!a.isNull && a.toString == "x");
  static assert(!is(SiteId == RoleId));
  assert(newId().length == 36);
}
