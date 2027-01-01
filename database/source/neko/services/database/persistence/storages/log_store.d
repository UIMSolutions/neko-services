/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.database.persistence.storages.log_store;

import neko.services.database.base;
import neko.services.database.domain;
import neko.services.database.ports;
import neko.services.database.persistence;
version (unittest) import neko.services.database;
import std.conv : octal;
import std.file : exists, mkdirRecurse, readText, rename, setAttributes;
import core.time : Duration, MonoTime, seconds;
import std.path : buildPath, dirName;
import std.stdio : File;
import std.traits : EnumMembers;
import vibe.data.json : Json, parseJsonString;

@safe:

/// Ausgehender Adapter: eine Datei je Protokoll im Verzeichnis `dir` (audit.jsonl, application.jsonl,
/// event.jsonl), ein JSON-Objekt je Zeile. Neue Einträge werden angehängt; nach dem Aufräumen wird die Datei
/// atomar ersetzt. Alle Einträge liegen zusätzlich im Speicher, gesucht wird dort.
/// Die Dateien sind nur für den Besitzer lesbar: das Audit-Protokoll nennt Benutzer und Adressen.
/// Unlesbare Zeilen (etwa nach einem Absturz mitten im Schreiben) werden beim Laden übersprungen.
///
/// While the storage does not answer, entries wait here and are written later. The pause between attempts matters: a
/// database driver logs its own failures, and storing each of those lines at once would fail and log again, without end.
final class BlobLogStore : ILogStore {
    private string dir;
    private MemoryLogStore memory;
    private size_t skipped;

    private IBlobStore blobs;
    private enum size_t maxWaiting = 10_000; // per log; then the oldest entry is lost
    private string[][LogKind] waiting;
    private MonoTime nextAttempt;
    /// Time between two attempts while the storage does not answer.
    Duration pause = 15.seconds;

    this(string dir, IBlobStore blobs = null) {
        this.dir = dir;
        this.blobs = blobs is null ? new FileBlobStore : blobs;
        memory = new MemoryLogStore;
        foreach (kind; [EnumMembers!LogKind])
            memory.restore(load(kind));
    }

    /// Zeilen, die beim Laden nicht lesbar waren.
    size_t skippedLines() const {
        return skipped;
    }

    LogEntry append(LogEntry entry) {
        auto stored = memory.append(entry);
        auto lines = waiting.get(stored.kind, null) ~ toJson(stored).toString;
        waiting[stored.kind] = lines.length > maxWaiting ? lines[$ - maxWaiting .. $] : lines;
        if (MonoTime.currTime >= nextAttempt)
            save();
        return stored;
    }

    /// Entries that the storage does not have yet.
    size_t waitingEntries() const {
        size_t n;
        foreach (lines; waiting)
            n += lines.length;
        return n;
    }

    private void save() {
        foreach (kind; [EnumMembers!LogKind])
            if (auto lines = waiting.get(kind, null))
                try {
                    blobs.addText(pathOf(kind), lines.join("\n") ~ "\n");
                    waiting.remove(kind);
                } catch (Exception) {
                    nextAttempt = MonoTime.currTime + pause;
                    return;
                }
    }

    LogPage find(LogKind kind, scope bool delegate(ref const LogEntry) @safe match, ulong before, size_t limit) {
        return memory.find(kind, match, before, limit);
    }

    size_t prune(LogKind kind, scope LogRetention delegate(string scope_) @safe retentionOf) {
        auto removed = memory.prune(kind, retentionOf);
        if (removed)
            rewrite(kind);
        return removed;
    }

    private void rewrite(LogKind kind) {
        auto text = appender!string;
        foreach (ref e; memory.all(kind)) {
            text ~= toJson(e).toString;
            text ~= "
";
        }
        blobs.putText(pathOf(kind), text[]);
        waiting.remove(kind); // the new content has them
    }

    private LogEntry[] load(LogKind kind) {
        LogEntry[] result;
        auto path = pathOf(kind);
        if (!blobs.exists(path))
            return result;
        foreach (line; blobs.getText(path).splitter('\n')) {
            if (line.strip.length == 0)
                continue;
            try {
                auto e = fromJson(parseJsonString(line));
                e.kind = kind;
                result ~= e;
            } catch (Exception)
                ++skipped;
        }
        return result;
    }

    private string pathOf(LogKind kind) {
        return buildPath(dir, logKindName(kind) ~ ".jsonl");
    }
}

private Json toJson(ref const LogEntry e) {
    auto j = Json.emptyObject;
    j["id"] = e.id;
    j["time"] = e.time;
    j["severity"] = severityName(e.severity);
    j["scope"] = e.scope_;
    j["category"] = e.category;
    if (e.kind == LogKind.audit) {
        j["actor"] = e.actor;
        j["address"] = e.address;
        j["action"] = e.action;
        j["target"] = e.target;
        j["success"] = e.success;
    }
    j["message"] = e.message;
    return j;
}

private LogEntry fromJson(Json j) {
    string text(string key) {
        auto v = j[key];
        return v.isString ? v.get!string : "";
    }

    LogEntry e;
    e.id = j["id"].get!ulong;
    e.time = text("time");
    e.severity = parseSeverity(text("severity"));
    e.scope_ = text("scope");
    e.category = text("category");
    e.actor = text("actor");
    e.address = text("address");
    e.action = text("action");
    e.target = text("target");
    e.success = j["success"].type == Json.Type.bool_ ? j["success"].get!bool : true;
    e.message = text("message");
    return e;
}

/// Ausgehender Adapter: Einstellungen der Protokolle je Bereich als JSON-Datei.
/// Eine beschädigte Datei bricht den Start ab, statt stillschweigend zu den Voreinstellungen zurückzukehren:
/// sonst wäre etwa eine abgeschaltete Kategorie unbemerkt wieder an oder eine eingeschaltete aus.
final class BlobLogSettingsStore : ILogSettingsStore {
    private string path;

    private IBlobStore blobs;

    /// `path`: key in `blobs` (default: the file system).
    this(string path, IBlobStore blobs = null) {
        this.path = path;
        this.blobs = blobs is null ? new FileBlobStore : blobs;
    }

    LogPolicy[string] load() {
        LogPolicy[string] result;
        if (!blobs.exists(path))
            return result;
        auto document = parseJsonString(blobs.getText(path));
        foreach (string name, j; document["scopes"].byKeyValue) {
            LogPolicy policy;
            foreach (kind; [EnumMembers!LogKind]) {
                auto s = j[logKindName(kind)];
                if (s.type == Json.Type.object)
                    policy[kind] = settingsFromJson(s, policy[kind]);
            }
            result[name] = policy;
        }
        return result;
    }

    void save(LogPolicy[string] policies) {
        auto scopes = Json.emptyObject;
        foreach (name, policy; policies) {
            auto j = Json.emptyObject;
            foreach (kind; [EnumMembers!LogKind])
                j[logKindName(kind)] = settingsToJson(policy[kind]);
            scopes[name] = j;
        }
        auto document = Json.emptyObject;
        document["scopes"] = scopes;
        blobs.putText(path, document.toPrettyString());
    }
}

private Json settingsToJson(LogSettings s) {
    auto j = Json.emptyObject;
    j["enabled"] = s.enabled;
    j["minSeverity"] = severityName(s.minSeverity);
    j["retentionDays"] = s.retentionDays;
    j["maxEntries"] = s.maxEntries;
    auto cats = Json.emptyArray;
    foreach (c; s.categories)
        cats ~= Json(c);
    j["categories"] = cats;
    return j;
}

/// Fehlende Felder behalten den Wert von `base` (Dateien älterer Versionen).
private LogSettings settingsFromJson(Json j, LogSettings base) {
    auto s = base;
    if (j["enabled"].isBoolean)
        s.enabled = j["enabled"].get!bool;
    if (j["minSeverity"].isString)
        s.minSeverity = parseSeverity(j["minSeverity"].get!string);
    if (j["retentionDays"].isInteger)
        s.retentionDays = j["retentionDays"].get!int;
    if (j["maxEntries"].isInteger)
        s.maxEntries = j["maxEntries"].get!size_t;
    if (j["categories"].isArray) {
        s.categories = null;
        foreach (c; j["categories"].byValue)
            s.categories ~= c.get!string;
    }
    return s;
}

unittest {
    import std.algorithm : map;
    import std.array : array;
    import std.exception : assertThrown;
    import std.file : append, getAttributes, rmdirRecurse, tempDir, write;
    import std.uuid : randomUUID;

    auto dir = buildPath(tempDir, "hdb-logs-" ~ randomUUID().toString);
    scope (exit)
        if (exists(dir))
            rmdirRecurse(dir);

    auto store = new BlobLogStore(buildPath(dir, "logs"));
    LogEntry a;
    a.kind = LogKind.audit;
    a.time = "2026-11-08T10:00:00.000Z";
    a.scope_ = "acme";
    a.category = "auth";
    a.actor = "ann";
    a.address = "10.0.0.1";
    a.action = "login";
    a.success = false;
    a.severity = LogSeverity.warning;
    a.message = "Invalid tenant, user name or password\nsecond line";
    store.append(a);
    LogEntry ev;
    ev.kind = LogKind.event;
    ev.time = "2026-11-08T11:00:00.000Z";
    ev.scope_ = "system";
    ev.category = "server";
    ev.message = "Server started";
    store.append(ev);
    a.time = "2026-11-08T12:00:00.000Z";
    a.success = true;
    a.severity = LogSeverity.info;
    a.message = "";
    store.append(a);
    assert((getAttributes(buildPath(dir, "logs", "audit.jsonl")) & octal!777) == octal!600);

    // Ein abgebrochener Schreibvorgang hinterlässt eine halbe Zeile
    append(buildPath(dir, "logs", "audit.jsonl"), `{"id":99,"time":"2026-`);

    bool everything(ref const LogEntry) {
        return true;
    }

    auto reloaded = new BlobLogStore(buildPath(dir, "logs"));
    assert(reloaded.skippedLines == 1);
    auto page = reloaded.find(LogKind.audit, &everything, 0, 10);
    assert(page.total == 2 && page.entries[1].message == "Invalid tenant, user name or password\nsecond line");
    assert(!page.entries[1].success && page.entries[1].severity == LogSeverity.warning && page.entries[1].address == "10.0.0.1");
    assert(reloaded.find(LogKind.event, &everything, 0, 10).entries[0].message == "Server started");
    // Ids laufen nach dem Laden weiter
    auto next = reloaded.append(ev);
    assert(next.id == 4);

    // Aufräumen ersetzt die Datei
    assert(reloaded.prune(LogKind.audit, (string) => LogRetention("2026-11-08T11:00:00.000Z", 100)) == 1);
    auto pruned = new BlobLogStore(buildPath(dir, "logs"));
    assert(pruned.skippedLines == 0);
    assert(pruned.find(LogKind.audit, &everything, 0, 10).entries.map!(e => e.time).array == ["2026-11-08T12:00:00.000Z"]);

    // Einstellungen
    auto settingsPath = buildPath(dir, "hdb-logs.json");
    auto settings = new BlobLogSettingsStore(settingsPath);
    assert(settings.load().length == 0);
    LogPolicy policy;
    policy.audit.categories = ["auth", "data", "logs"];
    policy.event.minSeverity = LogSeverity.warning;
    policy.application.retentionDays = 7;
    settings.save(["acme": policy]);
    auto loaded = settings.load();
    assert(loaded["acme"].audit.categories == ["auth", "data", "logs"]);
    assert(loaded["acme"].event.minSeverity == LogSeverity.warning && loaded["acme"].application.retentionDays == 7);

    // Ältere Datei ohne manche Felder: Voreinstellung
    write(settingsPath, `{"scopes":{"beta":{"audit":{"enabled":false}}}}`);
    auto partial = settings.load()["beta"];
    assert(!partial.audit.enabled && partial.audit.retentionDays == 365 && partial.event.enabled);
    write(settingsPath, "{broken");
    assertThrown(settings.load());
}
