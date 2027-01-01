/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Suel (aka UIManufaktur)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UIManufaktur)
*****************************************************************************************************************/
// Adapted for Neko Database from uim-databases. See docs/uim-databases.md.
module neko.services.database.domain.services.graph;

import std.algorithm : reverse;
import std.exception : enforce;

@safe:

/// Unweighted paths over an already authorized snapshot. No shared graph registry.
struct GraphSnapshot {
    private string[][string] adjacent;

    /// A detached adjacency list including isolated vertices and parallel arcs.
    string[][string] adjacency() const {
        string[][string] result;
        foreach (id, edges; adjacent) result[id] = edges.dup;
        return result;
    }

    void clearOutgoing(string id) {
        enforce(id in adjacent, "Unknown node");
        adjacent[id] = null;
    }

    /// Reject deletion when another node still points here.
    bool removeNode(string id) {
        import std.algorithm : canFind;
        foreach (source, edges; adjacent)
            if (source != id && edges.canFind(id)) return false;
        return adjacent.remove(id);
    }

    void addNode(string id) {
        enforce(id.length > 0, "Empty node identifier");
        if (id !in adjacent) adjacent[id] = null;
    }

    void addEdge(string source, string target, bool directed = true) {
        enforce(source in adjacent && target in adjacent, "Unknown graph endpoint");
        adjacent[source] ~= target;
        if (!directed && source != target) adjacent[target] ~= source;
    }

    /// Breadth-first search. Ties follow insertion order. Missing or unreachable returns [].
    string[] findShortestPath(string start, string goal) const {
        if (start !in adjacent || goal !in adjacent) return [];
        string[string] parent;
        parent[start] = start;
        string[] queue = [start];
        for (size_t head = 0; head < queue.length; ++head) {
            auto current = queue[head];
            if (current == goal) {
                string[] path = [current];
                while (current != start) {
                    current = parent[current];
                    path ~= current;
                }
                reverse(path);
                return path;
            }
            foreach (next; adjacent[current]) {
                if (next in parent) continue;
                parent[next] = current;
                queue ~= next;
            }
        }
        return [];
    }
}

unittest {
    import std.exception : assertThrown;
    GraphSnapshot g;
    foreach (id; ["a", "b", "c", "d"]) g.addNode(id);
    g.addEdge("a", "b", false);
    g.addEdge("b", "c");
    g.addEdge("a", "c");
    g.addEdge("c", "d");
    assert(g.findShortestPath("a", "d") == ["a", "c", "d"]);
    assert(g.findShortestPath("d", "a").length == 0);
    assert(g.findShortestPath("b", "b") == ["b"]);
    assert(g.findShortestPath("x", "x").length == 0);
    assertThrown(g.addEdge("x", "a"));
}
