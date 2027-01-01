/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// What every layer may use: the standard library and JSON as a data type. Nothing here needs an event loop.
/// `vibe.data.json` is the one module of vibe.d that the inner layers see; the architecture test allows no other.
module neko.services.database.base;

public:
    import uim.core.mixins.version_ : ShowModule;
    import uim.oop;

    import std.algorithm;
    import std.array;
    import std.conv;
    import std.file;
    import std.functional;
    import std.path;
    import std.process;
    import std.stdio;
    import std.string;
    import std.uni;

    import vibe.data.json;
