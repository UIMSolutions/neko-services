// SPDX-License-Identifier: Apache-2.0
module app;
import exports : ExportRules;

import neko.services.events.edge.broker;
import neko.services.database.persistence.storages.blobs.sqlite;
import neko.services.database.persistence.storages.blobs.postgres;
import neko.services.database.ports.storages.blobs : IBlobStore;
import neko.services.database.persistence.storages.blobs.scoped;
import vibe.http.server;
import vibe.stream.operations : readAllUTF8;
import vibe.core.core : runApplication;
import std.process : environment;
import std.json : J = JSONValue, parseJSON;
import std.conv : to;
import std.exception : enforce;
import std.ascii : isAlphaNum;
import std.algorithm : all;

@safe:

string groups(EventBus bus) {
    auto html = `<div class="card table-responsive"><table class="table table-vcenter"><thead><tr>
        <th>Topic</th><th>Gruppe</th><th>Offset</th><th>Rückstand</th><th>Status</th></tr></thead><tbody>`;
    foreach (row; parseJSON(bus.status()).arrayNoRef) {
        auto topic = row["topic"].str, group = row["group"].str;
        auto offset = row["next"].integer.to!string;
        // Topic and group use the broker's restricted ASCII grammar.
        auto action = row["dead"].boolean ?
            `<button class="btn btn-warning" hx-post="/retry" hx-target="#groups" hx-vals='{"topic":"` ~
            topic ~ `","group":"` ~ group ~ `","offset":"` ~ offset ~ `"}'>Erneut freigeben</button>` :
            `<span class="badge bg-green-lt">Aktiv</span>`;
        html ~= "<tr><td>" ~ topic ~ "</td><td>" ~ group ~ "</td><td>" ~ offset ~
            "</td><td>" ~ row["lag"].integer.to!string ~ "</td><td>" ~ action ~ "</td></tr>";
    }
    return html ~ "</tbody></table></div>";
}

string required(string name) {
    auto value = environment.get(name, "");
    enforce(value.length, "Missing " ~ name);
    return value;
}

private IBlobStore openStore() {
    auto kind = environment.get("BUS_STORAGE", "sqlite");
    if (kind == "sqlite") {
        enforce(!environment.get("BUS_POSTGRES_URL", "").length, "Unexpected PostgreSQL configuration");
        auto file = required("BUS_DB");
        enforce(file != ":memory:", "Persistent SQLite path required");
        return new SqliteBlobStore(file);
    }
    enforce(kind == "postgres" && !environment.get("BUS_DB", "").length, "Invalid storage configuration");
    auto url = required("BUS_POSTGRES_URL");
    try return new PostgresBlobStore(url, false);
    catch (Exception) throw new Exception("PostgreSQL unavailable");
}

private string metrics(EventBus bus) {
    long groups, lag, blocked;
    foreach (row; parseJSON(bus.status()).arrayNoRef) {
        ++groups;
        lag += row["lag"].integer;
        if (row["dead"].boolean) ++blocked;
    }
    return "neko_event_groups " ~ groups.to!string ~ "\n" ~
        "neko_event_group_lag " ~ lag.to!string ~ "\n" ~
        "neko_event_quarantined_groups " ~ blocked.to!string ~ "\n";
}

int main() {
    auto producer = required("BUS_PRODUCER"), consumer = required("BUS_CONSUMER"),
        admin = required("BUS_ADMIN");
    foreach (token; [producer, consumer, admin])
        enforce(token.length >= 32 && token.all!isAlphaNum, "Expected long alphanumeric tokens");
    enforce(producer != consumer && admin != consumer && admin != producer, "Use distinct tokens");
    auto tenant = required("BUS_TENANT");
    enforce(tenant.all!isAlphaNum, "Invalid tenant");
    auto keep = environment.get("BUS_RETAIN_ACKED", "-1").to!long;
    enforce(keep >= -1, "Invalid retention");
    auto db = openStore();
    scope(exit) db.close();
    db.claim();
    EventBus bus = new EdgeLog(new ScopedBlobStore(db, "events/" ~ tenant), required("BUS_DOMAIN"), keep);
    auto leaseMode = environment.get("BUS_REQUIRE_LEASES", "0");
    enforce(leaseMode == "0" || leaseMode == "1", "Invalid lease mode");
    auto rules = ExportRules(environment.get("BUS_EXPORT_ROUTES", ""), bus,
        [producer, consumer, admin], new ScopedBlobStore(db, "events/" ~ tenant), leaseMode == "1");
    auto settings = new HTTPServerSettings;
    settings.bindAddresses = ["127.0.0.1"];
    settings.port = environment.get("BUS_PORT", "8097").to!ushort;
    settings.maxRequestSize = 1048576;
    void handle(HTTPServerRequest req, HTTPServerResponse res) {
        res.headers["Cache-Control"] = "no-store";
        res.headers["X-Content-Type-Options"] = "nosniff";
        res.headers["Content-Security-Policy"] = "default-src 'self'; frame-ancestors 'none'; form-action 'self'; base-uri 'none'; img-src 'self' data:";
        auto path = req.requestPath.toString();
        if (req.method == HTTPMethod.GET) {
            switch (path) {
                case "/live": return res.writeBody("ok", "text/plain");
                case "/ready":
                    try {
                        db.ping();
                        bus.status();
                    } catch (Exception) {
                        return res.writeBody("unavailable", 503, "text/plain");
                    }
                    return res.writeBody("ready", "text/plain");
                case "/": return res.writeBody(import("admin.html"), "text/html; charset=utf-8");
                case "/admin.js": return res.writeBody(import("admin.js"), "application/javascript");
                case "/htmx.js": return res.writeBody(import("htmx.min.js"), "application/javascript");
                case "/tabler.css": return res.writeBody(import("tabler.min.css"), "text/css");
                default: break;
            }
        }
        auto auth = req.headers.get("Authorization", "");
        bool isAdmin = auth == "Bearer " ~ admin;
        bool isProducer = auth == "Bearer " ~ producer;
        bool isConsumer = auth == "Bearer " ~ consumer;
        if (req.method == HTTPMethod.POST && (path == "/v1/export/peek" || path == "/v1/export/confirm")) {
            import std.algorithm : startsWith;
            if (!auth.startsWith("Bearer ") || !rules.known(auth[7 .. $]))
                return res.writeBody("Unauthorized", 401, "text/plain");
            try {
                auto body = parseJSON(req.bodyReader.readAllUTF8(false, 1048576), 4);
                auto result = rules.execute(bus, auth[7 .. $], path, body);
                return res.writeBody(result.toString(), "application/json");
            } catch (Exception) {
                return res.writeBody("Export rejected", 409, "text/plain");
            }
        }
        if (!isAdmin && !isProducer && !isConsumer)
            return res.writeBody("Unauthorized", 401, "text/plain");
        try {
            if (isAdmin && req.method == HTTPMethod.GET && path == "/metrics")
                return res.writeBody(metrics(bus), "text/plain; version=0.0.4");
            if (isAdmin && req.method == HTTPMethod.GET && path == "/groups")
                return res.writeBody(groups(bus), "text/html; charset=utf-8");
            if (isAdmin && req.method == HTTPMethod.GET && path == "/v1/status")
                return res.writeBody(bus.status(), "application/json");
            if (req.method != HTTPMethod.POST)
                return res.writeBody("Forbidden", 403, "text/plain");
            if (isAdmin && path == "/retry") {
                bus.retry(req.form["topic"], req.form["group"], req.form["offset"].to!long);
                return res.writeBody(groups(bus), "text/html; charset=utf-8");
            }
            auto body = parseJSON(req.bodyReader.readAllUTF8(false, 1048576), 4);
            auto topic = body["topic"].str;
            if (isConsumer && rules.protects(topic, body["group"].str))
                return res.writeBody("Forbidden", 403, "text/plain");
            auto reply = J.emptyObject;
            if (isAdmin && path == "/v1/subscribe")
                bus.subscribe(topic, body["group"].str);
            else if (isProducer && path == "/v1/publish")
                reply["offset"] = bus.publish(topic, body["id"].str, body["payload"].str);
            else if (isConsumer && path == "/v1/peek") {
                auto msg = bus.peek(topic, body["group"].str);
                if (msg.id.length) {
                    reply["id"] = msg.id;
                    reply["payload"] = msg.payload;
                    reply["offset"] = msg.offset;
                    reply["attempt"] = msg.attempt;
                    reply["dead"] = msg.dead;
                }
            } else if (isConsumer && path == "/v1/settle")
                bus.settle(topic, body["group"].str, body["offset"].integer,
                    body["attempt"].integer, body["accepted"].boolean);
            else if (isAdmin && path == "/v1/retry")
                bus.retry(topic, body["group"].str, body["offset"].integer);
            else return res.writeBody("Forbidden", 403, "text/plain");
            return res.writeBody(reply.toString(), "application/json");
        } catch (Exception) {
            return res.writeBody("Request rejected", 400, "text/plain");
        }
    }
    auto listener = listenHTTP(settings, &handle);
    scope(exit) listener.stopListening();
    return runApplication();
}
