/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Runs the unit tests of all modules. Several processes can share the work: HDB_TEST_SHARD=2/6 runs every sixth module.
/// tests/run.sh starts them at the same time. HDB_TEST_FILTER=text runs only the modules with this text in the name.
module tests.runner;

version (unittest):

import core.runtime : Runtime, UnitTestResult;
import core.time : MonoTime;
import std.algorithm : canFind, sort, startsWith;
import std.array : array, split;
import std.conv : to;
import std.process : environment;
import std.stdio : stderr;

shared static this() {
    Runtime.extendedModuleUnitTester = &run;
}

private UnitTestResult run() {
    auto shard = environment.get("HDB_TEST_SHARD", "1/1").split("/");
    immutable number = shard[0].to!size_t, count = shard[1].to!size_t;
    auto filter = environment.get("HDB_TEST_FILTER", "");
    UnitTestResult result;
    size_t position;
    foreach (m; ModuleInfo) {
        if (m is null || m.unitTest is null)
            continue;
        if (!m.name.startsWith("neko.") && !m.name.startsWith("tests."))
            continue;
        if (!m.name.canFind(filter) || position++ % count != number - 1)
            continue;
        result.executed++;
        immutable start = MonoTime.currTime;
        try {
            m.unitTest()();
            result.passed++;
        } catch (Throwable t) {
            stderr.writeln("FAILED ", m.name, "\n", t);
            continue;
        }
        immutable ms = (MonoTime.currTime - start).total!"msecs";
        if (ms >= 1000)
            stderr.writeln("slow: ", m.name, " ", ms, " ms");
    }
    result.runMain = false;
    result.summarize = true;
    return result;
}
