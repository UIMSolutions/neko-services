// SPDX-License-Identifier: Apache-2.0
module exports;

import neko.services.events.edge.ports : EventBus;
import std.algorithm : all, canFind;
import std.ascii : isAlphaNum;
import std.exception : enforce;
import std.json : J = JSONValue, parseJSON;

@safe:

/// Trusted startup configuration. A separate export principal per group.
struct ExportRules {
    private J[string] routes;

    this(string config, EventBus bus, string[] reserved) {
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
                routes[token] = item;
            }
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
