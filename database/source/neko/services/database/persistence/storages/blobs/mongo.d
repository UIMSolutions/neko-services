/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Blobs in MongoDB. Two collections:
///
///   hdb_heads  { _id: key, generation, size, parts }   what is valid
///   hdb_parts  { _id: "key|generation|part", key, generation, part, data }
///
///   hdb_lock   { _id: "writer", owner, until }         the server that may write
///
/// `write` stores the parts of a new generation first and then replaces the head, one atomic step, so this needs no
/// replica set. Parts stay below the 16 MB limit of a document.
///
/// vibe.d's driver suspends the calling fiber. The SQL core calls its storage while it holds a lock, where another
/// request must not run in between. Hence the driver lives in a thread of its own and callers wait for it.
///
/// MongoDB has no lock that ends with its holder, so `claim` takes a lease of 20 seconds that the thread renews every 5.
/// After a crash the next server waits until the lease is over. A server that lost its lease refuses to write.
/// The clocks of the servers may differ by a few seconds.
module neko.services.database.persistence.storages.blobs.mongo;

import neko.services.database.ports.storages.blobs;
import core.sync.condition : Condition;
import core.sync.mutex : Mutex;
import core.thread : Thread;
import core.time : Duration, MonoTime, msecs, seconds;
import std.algorithm : map, min, sort;
import std.array : array;
import std.conv : to;
import std.datetime : Clock, UTC;
import std.exception : enforce;
import std.string : indexOf;
import vibe.data.bson : Bson, BsonBinData, BsonDate;
import vibe.db.mongo.client : MongoClient;
import vibe.db.mongo.collection : MongoCollection;
import vibe.db.mongo.mongo : connectMongoDB;

@safe:

final class MongoBlobStore : IBlobStore {
    private enum size_t partSize = 8 * 1024 * 1024;
    private Worker worker;
    private MongoCollection heads, parts, locks; // only used by the worker
    private enum leaseTime = 20.seconds, renewTime = 5.seconds;
    private string owner; // set while this server holds or wants the lease
    private MonoTime renewed;
    /// How long `claim` waits for the lease of another server to end.
    Duration patience = 25.seconds;

    /// `uri`: mongodb://user:password@host:27017
    this(string uri, string database) {
        enforce(uri.length && database.length, "HDB_STORAGE=mongodb needs HDB_MONGODB_URI and HDB_MONGODB_DATABASE");
        worker = new Worker;
        scope (failure)
            worker.stop();
        worker.run({
            auto db = connect(uri, database);
            heads = db.heads;
            parts = db.parts;
            locks = db.locks;
            heads.countDocuments(Bson.emptyObject); // fail at the start, not at the first request
        });
    }

    string kind() const {
        return "mongodb";
    }

    bool exists(string key) {
        bool found;
        worker.run({ found = !heads.findOne(["_id": Bson(key)]).isNull; });
        return found;
    }

    immutable(ubyte)[] read(string key, size_t limit = 0) {
        immutable(ubyte)[] content;
        worker.run({
            auto head = heads.findOne(["_id": Bson(key)]);
            enforce(!head.isNull, "Not stored: " ~ key);
            immutable generation = head["generation"].get!long;
            foreach (part; 0 .. head["parts"].get!long) {
                auto doc = parts.findOne(["_id": Bson(partId(key, generation, part))]);
                enforce(!doc.isNull, "MongoDB: a part of " ~ key ~ " is missing");
                content ~= doc["data"].get!BsonBinData.rawData;
                if (limit && content.length >= limit) {
                    content = content[0 .. limit];
                    break;
                }
            }
        });
        return content;
    }

    void write(string key, const(ubyte)[] content) {
        auto data = content.idup;
        change({
            auto head = heads.findOne(["_id": Bson(key)]);
            immutable generation = head.isNull ? 1 : head["generation"].get!long + 1;
            // left over from a write that did not get as far as the head
            parts.deleteMany(["key": Bson(key), "generation": Bson(generation)]);
            immutable count = store(key, generation, 0, data);
            saveHead(key, generation, count, data.length, head.isNull);
            parts.deleteMany(["key": Bson(key), "generation": Bson(["$lt": Bson(generation)])]);
        });
    }

    void append(string key, const(ubyte)[] content) {
        auto data = content.idup;
        change({
            auto head = heads.findOne(["_id": Bson(key)]);
            immutable generation = head.isNull ? 1 : head["generation"].get!long;
            immutable first = head.isNull ? 0 : head["parts"].get!long;
            immutable size = head.isNull ? 0 : head["size"].get!long;
            parts.deleteMany(["key": Bson(key), "generation": Bson(generation), "part": Bson(["$gte": Bson(first)])]);
            immutable count = store(key, generation, first, data);
            saveHead(key, generation, first + count, size + data.length, head.isNull);
        });
    }

    void remove(string key) {
        change({
            heads.deleteOne(["_id": Bson(key)]);
            parts.deleteMany(["key": Bson(key)]);
        });
    }

    BlobInfo[] list(string directory) {
        BlobInfo[] result;
        immutable prefix = directory ~ "/";
        worker.run({
            foreach (head; heads.find(["_id": below(directory)])) {
                auto name = head["_id"].get!string[prefix.length .. $];
                if (name.indexOf('/') < 0)
                    result ~= BlobInfo(name, head["size"].get!long);
            }
        });
        result.sort!((a, b) => a.name < b.name);
        return result;
    }

    bool hasTree(string directory) {
        bool found;
        worker.run({ found = !heads.findOne(["_id": below(directory)]).isNull; });
        return found;
    }

    void removeTree(string directory) {
        change({
            heads.deleteMany(["_id": below(directory)]);
            parts.deleteMany(["key": below(directory)]);
        });
    }

    void claim() {
        import std.uuid : randomUUID;

        owner = (() @trusted => randomUUID.toString)();
        immutable end = MonoTime.currTime + patience;
        for (;;) {
            bool mine;
            worker.run({ mine = takeLease(); });
            if (mine)
                break;
            if (MonoTime.currTime >= end) {
                owner = null;
                throw new Exception("The MongoDB database is in use by another server");
            }
            (() @trusted => Thread.sleep(500.msecs))();
        }
        worker.every(renewTime, { takeLease(); });
    }

    /// Takes or renews the lease; false if another server has it. Runs in the worker.
    private bool takeLease() {
        auto now = Clock.currTime(UTC());
        auto lease = ["owner": Bson(owner), "until": Bson(BsonDate(now + leaseTime))];
        auto free = Bson(["_id": Bson("writer"), "$or": Bson([Bson(["owner": Bson(owner)]),
                    Bson(["until": Bson(["$lt": Bson(BsonDate(now))])])])]);
        immutable asked = MonoTime.currTime;
        locks.updateOne(free, ["$set": Bson(lease)]);
        auto current = locks.findOne(["_id": Bson("writer")]);
        if (current.isNull) {
            lease["_id"] = Bson("writer");
            try
                locks.insertOne(Bson(lease));
            catch (Exception) { // another server was faster
            }
            current = locks.findOne(["_id": Bson("writer")]);
        }
        if (current.isNull || current["owner"].get!string != owner)
            return false;
        renewed = asked;
        return true;
    }

    /// Runs a change in the worker, unless another server may have taken over.
    private void change(scope void delegate() @safe work) {
        worker.run({
            if (owner.length && MonoTime.currTime - renewed > leaseTime / 2)
                enforce(takeLease(), "another server has taken over this database; nothing was written");
            work();
        });
    }

    void ping() {
        worker.run({ heads.findOne(["_id": Bson("")]); });
    }

    void close() {
        if (owner.length)
            try
                worker.run({ locks.deleteOne(["_id": Bson("writer"), "owner": Bson(owner)]); });
            catch (Exception) { // the lease ends by itself
            }
        worker.stop();
    }

    private static Bson below(string directory) {
        return Bson(["$gt": Bson(directory ~ "/"), "$lt": Bson(directory ~ "0")]); // '0' follows '/'
    }

    private static string partId(string key, long generation, long part) {
        return key ~ "|" ~ generation.to!string ~ "|" ~ part.to!string;
    }

    private long store(string key, long generation, long first, immutable(ubyte)[] data) {
        long count;
        do {
            immutable size = min(partSize, data.length);
            auto doc = Bson.emptyObject;
            doc["_id"] = Bson(partId(key, generation, first + count));
            doc["key"] = Bson(key);
            doc["generation"] = Bson(generation);
            doc["part"] = Bson(first + count);
            doc["data"] = Bson(BsonBinData(BsonBinData.Type.generic, data[0 .. size]));
            parts.insertOne(doc);
            data = data[size .. $];
            ++count;
        }
        while (data.length);
        return count;
    }

    private void saveHead(string key, long generation, long count, long size, bool isNew) {
        auto doc = Bson.emptyObject;
        doc["_id"] = Bson(key);
        doc["generation"] = Bson(generation);
        doc["parts"] = Bson(count);
        doc["size"] = Bson(size);
        if (isNew)
            heads.insertOne(doc);
        else
            heads.replaceOne(["_id": Bson(key)], doc);
    }
}

private struct Collections {
    MongoCollection heads, parts, locks;
}

private Collections connect(string uri, string database) @trusted {
    import vibe.db.mongo.collection : IndexModel;

    auto db = connectMongoDB(uri).getDatabase(database);
    auto result = Collections(db["hdb_heads"], db["hdb_parts"], db["hdb_lock"]);
    IndexModel model;
    model.keys = Bson(["key": Bson(1), "generation": Bson(1)]);
    result.parts.createIndex(model);
    return result;
}

/// One thread that runs one piece of work at a time; `run` waits for it and passes its exception on.
private final class Worker {
    private Mutex mutex;
    private Condition changed;
    private void delegate() @safe job;
    private Exception failure;
    private bool done = true, stopping;
    private Thread thread;
    private void delegate() @safe tick;
    private Duration interval;
    private MonoTime ticked;

    this() @trusted {
        mutex = new Mutex;
        changed = new Condition(mutex);
        thread = new Thread(&loop);
        thread.isDaemon = true;
        thread.start();
    }

    /// The caller blocks until the work is done, so `work` may use its stack.
    void run(scope void delegate() @safe work) @trusted {
        synchronized (this) { // one caller at a time
            synchronized (mutex) {
                enforce(!stopping, "The MongoDB connection is closed");
                job = cast(void delegate() @safe) work;
                done = false;
                changed.notifyAll();
                while (!done)
                    changed.wait();
                job = null;
                if (failure !is null) {
                    auto e = failure;
                    failure = null;
                    throw new Exception("MongoDB: " ~ e.msg, e);
                }
            }
        }
    }

    /// Runs `work` in between, about once in `time`. Its errors are left to the next piece of work.
    void every(Duration time, void delegate() @safe work) @trusted {
        synchronized (mutex) {
            interval = time;
            ticked = MonoTime.currTime;
            tick = work;
            changed.notifyAll();
        }
    }

    void stop() @trusted {
        synchronized (mutex) {
            stopping = true;
            changed.notifyAll();
        }
        if (thread !is null)
            thread.join();
        thread = null;
    }

    private void loop() @trusted {
        while (true) {
            void delegate() @safe current;
            bool due;
            synchronized (mutex) {
                while (!stopping && !due && (job is null || done)) {
                    if (tick is null)
                        changed.wait();
                    else
                        changed.wait(interval);
                    due = tick !is null && MonoTime.currTime - ticked >= interval;
                }
                if (stopping)
                    return;
                if (!due)
                    current = job;
            }
            if (due) {
                ticked = MonoTime.currTime;
                try
                    tick();
                catch (Exception) { // change() tries again
                }
                continue;
            }
            Exception error;
            try
                current();
            catch (Exception e)
                error = e;
            synchronized (mutex) {
                failure = error;
                done = true;
                changed.notifyAll();
            }
        }
    }
}
