// SPDX-License-Identifier: Apache-2.0
module exports;

import neko.services.events.edge.ports : EventBus;
import std.algorithm : all, canFind;
import std.ascii : isAlphaNum;
import std.exception : enforce;
import neko.services.database.persistence.storages.blobs.scoped : ScopedBlobStore;
import neko.services.database.ports.storages.blobs : addText, getText, putText;
import std.datetime : Clock;
import std.conv : to;
import std.json : J = JSONValue, parseJSON;

@safe:

/// Trusted startup configuration. A separate export principal per group.
struct ExportRules {
    private J[string] routes;

    private ScopedBlobStore audit;

    this(string config, EventBus bus, string[] reserved, ScopedBlobStore audit, bool requireLeases) {
        this.audit = audit;
        enforce(!requireLeases || config.length, "Missing leased export routes");
        if (!config.length) return;
        try {
            foreach (item; parseJSON(config, 4).arrayNoRef) {
                auto token = item["token"].str;
                auto broker = item["broker"].str;
                enforce(token.length >= 32 && token.all!isAlphaNum && !reserved.canFind(token) &&
                    token !in routes && ["nats", "mqtt", "kafka", "amqp"].canFind(broker));
                enforce(bus.owns(item["tenant"].str, item["domain"].str));
                enforce(item["destination"].str.length && item["topic"].str.length &&
                    item["group"].str.length && !protects(item["topic"].str, item["group"].str));
                if (requireLeases || "validFrom" in item.objectNoRef || "validUntil" in item.objectNoRef) {
                    auto start = item["validFrom"].integer;
                    enforce(start > 0 && item["validUntil"].integer > start);
                }
                routes[token] = item;
            }
            enforce(!requireLeases || routes.length);
        } catch (Exception) {
            throw new Exception("Invalid export configuration");
        }
    }

    bool protects(string topic, string group) {
        foreach (route; routes)
            if (route["topic"].str == topic && route["group"].str == group) return true;
        return false;
    }

    bool known(string token) { return (token in routes) !is null; }

    J execute(EventBus bus, string token, string path, J body) {
        auto rule = routes[token];
        if ("validUntil" in rule.objectNoRef) {
            enum watermark = "events/exports-clock";
            auto now = Clock.currTime().toUnixTime();
            auto last = audit.exists(watermark) ? audit.getText(watermark, 32).to!long : 0L;
            bool allowed = now >= last && now >= rule["validFrom"].integer &&
                now < rule["validUntil"].integer && bus.owns(rule["tenant"].str, rule["domain"].str);
            if (now > last) audit.putText(watermark, now.to!string);
            auto entry = J.emptyObject;
            entry["time"] = now;
            entry["tenant"] = rule["tenant"];
            entry["domain"] = rule["domain"];
            entry["group"] = rule["group"];
            entry["topic"] = rule["topic"];
            entry["operation"] = path;
            entry["leaseValid"] = allowed;
            audit.addText("events/export-leases.jsonl", entry.toString() ~ "\n");
            enforce(allowed);
        }
        foreach (name; ["tenant", "domain", "topic", "group", "broker", "destination"])
            enforce(rule[name].str == body[name].str);
        auto topic = rule["topic"].str, group = rule["group"].str;
        auto event = bus.peek(topic, group);
        auto result = J.emptyObject;
        if (path == "/v1/export/peek") {
            if (event.id.length) {
                result["id"] = event.id;
                result["offset"] = event.offset;
                result["attempt"] = event.attempt;
                result["dead"] = event.dead;
                if (!event.dead) result["payload"] = event.payload;
            }
        } else {
            enforce(path == "/v1/export/confirm" && event.id.length && !event.dead &&
                event.id == body["id"].str && event.payload == body["payload"].str);
            bus.settle(topic, group, body["offset"].integer, body["attempt"].integer, true);
        }
        return result;
    }
}
