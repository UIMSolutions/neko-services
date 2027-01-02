// SPDX-License-Identifier: Apache-2.0
module neko.services.events.edge.ports;

@safe:

struct Message {
    string id, payload;
    long offset;
    long attempt;
    bool dead;
}

/// One instance per authenticated tenant and security domain.
interface EventBus {
    bool owns(string tenant, string domain) const;
    void subscribe(string topic, string group);
    long publish(string topic, string id, string payload);
    Message peek(string topic, string group);
    void settle(string topic, string group, long offset, long attempt, bool accepted);
    void retry(string topic, string group, long offset);
    long committed(string topic, string group);
    string status();
}
