/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The shared imports of the inner layers (domain, ports, application): Phobos only,
/// so that they can be tested and reused without vibe.d.
module uim.platform.custom_domain.base;

public {
  import core.time : dur, Duration, MonoTime;
  import std.algorithm;
  import std.array;
  import std.conv : to, ConvException;
  import std.datetime : Clock, Date, DateTime, SysTime, UTC;
  import std.exception : enforce;
  import std.format : format;
  import std.range : iota, retro, walkLength;
  import std.string;
  import std.typecons : Nullable, Tuple, tuple;
  import uim.core.mixins.version_ : ShowModule;
}
