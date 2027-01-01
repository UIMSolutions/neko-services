/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Health of the service: does the storage answer, and is the service shutting down?
module neko.services.database.application.services.health;

import neko.services.database.application.dtos.health;
import neko.services.database.ports.storages.blobs : IBlobStore;
import neko.services.database.ports.usecases.health : IHealthUseCase;
import core.time : Duration, MonoTime, seconds;

@safe:

final class HealthService : IHealthUseCase {
    private IBlobStore storage;
    private string mode, version_;
    private MonoTime started, checked;
    private HealthCheck last;
    private bool draining;
    /// The endpoints are public. Within this time they repeat the last answer instead of asking the storage again.
    Duration cacheFor = 2.seconds;

    this(IBlobStore storage, string mode, string version_) {
        this.storage = storage;
        this.mode = mode;
        this.version_ = version_;
        started = MonoTime.currTime;
    }

    HealthReport live() {
        return report([HealthCheck("process", true)]);
    }

    HealthReport ready() {
        return report([HealthCheck("lifecycle", !draining, draining ? "shutting down" : ""), storageCheck()]);
    }

    void drain() {
        draining = true;
    }

    private HealthCheck storageCheck() {
        immutable now = MonoTime.currTime;
        if (last.name.length && now - checked < cacheFor)
            return last;
        last = HealthCheck("storage", true);
        try
            storage.ping();
        catch (Exception) { // the message can name hosts and paths; it does not belong in a public answer
            last.up = false;
            last.detail = "the storage does not answer";
        }
        checked = MonoTime.currTime;
        last.milliseconds = (checked - now).total!"msecs";
        return last;
    }

    private HealthReport report(HealthCheck[] checks) {
        bool up = true;
        foreach (c; checks)
            up = up && c.up;
        return HealthReport(up, checks, mode, storage.kind, version_, (MonoTime.currTime - started).total!"seconds");
    }
}

unittest {
    import std.exception : enforce;

    static class Flaky : IBlobStore {
        bool broken;
        int pings;
        string kind() const { return "test"; }
        void ping() { ++pings; enforce(!broken, "db.internal:5432 refused"); }
        bool exists(string) { return false; }
        immutable(ubyte)[] read(string, size_t) { return null; }
        void write(string, const(ubyte)[]) {}
        void append(string, const(ubyte)[]) {}
        void remove(string) {}
        typeof(IBlobStore.init.list("")) list(string) { return null; }
        bool hasTree(string) { return false; }
        void removeTree(string) {}
        void claim() {}
        void close() {}
    }

    auto storage = new Flaky;
    auto health = new HealthService(storage, "multi", "1");
    assert(health.ready.up && health.ready.up && storage.pings == 1); // cached
    health.cacheFor = Duration.zero;
    storage.broken = true;
    auto r = health.ready;
    assert(!r.up && r.checks[1].detail == "the storage does not answer" && r.storage == "test");
    assert(health.live.up); // a restart does not repair the storage
    storage.broken = false;
    health.drain();
    assert(!health.ready.up && health.live.up);
}
