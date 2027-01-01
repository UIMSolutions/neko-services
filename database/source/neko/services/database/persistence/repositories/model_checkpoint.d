// SPDX-License-Identifier: Apache-2.0
/// One atomic blob per tenant. A checkpoint is not a SQL log or a replication event.
module neko.services.database.persistence.repositories.model_checkpoint;

import neko.services.database.persistence.storages.blobs.scoped : ScopedBlobStore;
import neko.services.database.ports.storages.blobs : getText, putText;
import std.exception : enforce;
import std.json : JSONValue, parseJSON;
import std.utf : validate;

@safe:

final class ModelCheckpoint {
    private ScopedBlobStore storage;
    package(neko.services.database) enum path = "models/checkpoint.json";
    package(neko.services.database) enum maxBytes = 16 * 1024 * 1024;

    this(ScopedBlobStore storage) {
        enforce(storage !is null && storage.scopeName.length, "Missing model scope");
        this.storage = storage;
    }

    bool exists() {
        return storage.exists(path);
    }

    void write(JSONValue payload) {
        auto root = JSONValue.emptyObject;
        root["format"] = "neko.local-models";
        root["revision"] = 1;
        root["tenant"] = storage.scopeName;
        root["data"] = payload;
        auto text = root.toString();
        checkEnvelope(text);
        storage.putText(path, text);
    }

    JSONValue read() {
        return decode(storage.getText(path, maxBytes + 1));
    }

    package(neko.services.database) JSONValue decode(string text) {
        checkEnvelope(text);
        auto root = parseJSON(text);
        enforce(root["format"].str == "neko.local-models" && root["revision"].integer == 1,
            "Unsupported local model format");
        enforce(root["tenant"].str == storage.scopeName, "Model scope mismatch");
        return root["data"];
    }

    // Bound nesting before recursive JSON parsing, ignoring quoted brackets.
    package(neko.services.database) static void checkEnvelope(string text) {
        enforce(text.length <= maxBytes, "Local model checkpoint exceeds 16 MiB");
        validate(text);
        size_t depth;
        bool quoted, escaped;
        foreach (char c; text) {
            if (escaped) escaped = false;
            else if (quoted && c == '\\') escaped = true;
            else if (c == '"') quoted = !quoted;
            else if (!quoted && (c == '[' || c == '{')) {
                ++depth;
                enforce(depth <= 64, "Model checkpoint nesting too deep");
            } else if (!quoted && (c == ']' || c == '}')) {
                enforce(depth > 0, "Invalid model checkpoint");
                --depth;
            }
        }
        enforce(!quoted && depth == 0, "Incomplete model checkpoint");
    }
}

unittest {
    import neko.services.database.persistence.storages.blobs.memory : MemoryBlobStore;
    import std.exception : assertThrown;
    import std.array : replicate;
    auto scoped = new ScopedBlobStore(new MemoryBlobStore(), "tenants/acme");
    auto checkpoint = new ModelCheckpoint(scoped);
    checkpoint.write(JSONValue("previous"));
    auto deep = JSONValue("end");
    foreach (i; 0 .. 64) deep = JSONValue([deep]);
    assertThrown(checkpoint.write(deep));
    assert(checkpoint.read().str == "previous");
    scoped.putText(ModelCheckpoint.path, " ".replicate(ModelCheckpoint.maxBytes + 1));
    assertThrown(checkpoint.read());
}
