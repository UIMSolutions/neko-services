/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.database.persistence.repositories.snapshot;

import neko.services.database.base;
import neko.services.database.domain;
import neko.services.database.ports;
import neko.services.database.persistence;

import uim.core.mixins.version_ : ShowModule;
mixin(ShowModule!());

@safe:

/// Gemeinsame Grundlage für Repositories mit einer Datei je Tabelle. Tabellen liegen zum Abfragen im Speicher,
/// flush schreibt die ganze Tabelle neu: Aufwand O(Tabelle) je Schreibvorgang. Die Datei wird über eine temporäre
/// Datei und rename ersetzt, nach einem Absturz liegt also der alte oder der neue Stand vor, nie ein halber.
/// Eine beschädigte Datei bricht den Start ab, statt die Tabelle stillschweigend zu verlieren.
abstract class SnapshotTableRepository : ITableRepository, IDurableTableRepository {
    private string directory, extension;
    private IBlobStore blobs;
    private ColumnTable[string] store;

    protected this(string directory, string extension, IBlobStore blobs) {
        this.directory = directory;
        this.extension = extension;
        this.blobs = blobs is null ? new FileBlobStore : blobs;
    }

    /// Inhalt der Datei einer Tabelle. Textformate leiten von TextTableRepository ab.
    protected abstract immutable(ubyte)[] encodeBytes(ColumnTable table);
    /// Liest den Inhalt einer Datei vollständig und prüft ihn; wirft bei jedem Fehler.
    protected abstract ColumnTable decodeBytes(immutable(ubyte)[] content);

    /// Liest alle Tabellen; die abgeleitete Klasse ruft das am Ende ihres Konstruktors auf.
    protected final void loadAll() {
        foreach (entry; blobs.list(directory)) {
            if (!entry.name.endsWith("." ~ extension))
                continue;
            auto table = decodeBytes(blobs.read(buildPath(directory, entry.name)));
            enforce(table.name.toLower == entry.name.stripExtension,
                "The table name does not match the file: " ~ entry.name);
            store[table.name.toLower] = table;
        }
    }

    bool exists(string name) {
        return (name.toLower in store) !is null;
    }

    ColumnTable get(string name) {
        auto p = name.toLower in store;
        enforce(p, "Table not found: " ~ name);
        return *p;
    }

    void save(ColumnTable table) {
        store[table.name.toLower] = table;
    }

    void remove(string name) {
        store.remove(name.toLower);
    }

    string[] list() {
        return store.keys.sort.array;
    }

    void flush(string name) {
        auto key = name.toLower;
        auto path = buildPath(directory, key ~ "." ~ extension);
        auto table = key in store;
        if (table is null) {
            blobs.remove(path);
            return;
        }
        blobs.write(path, encodeBytes(*table));
    }
}

/// Für Textformate: die Datei ist UTF-8, ungültiger Text bricht den Start ab.
abstract class TextTableRepository : SnapshotTableRepository {
    protected this(string directory, string extension, IBlobStore blobs) {
        super(directory, extension, blobs);
    }

    protected abstract string encode(ColumnTable table);
    protected abstract ColumnTable decode(string content);

    protected override immutable(ubyte)[] encodeBytes(ColumnTable table) {
        return cast(immutable(ubyte)[]) encode(table);
    }

    protected override ColumnTable decodeBytes(immutable(ubyte)[] content) {
        import std.utf : validate;

        auto text = cast(string) content;
        validate(text);
        return decode(text);
    }
}
