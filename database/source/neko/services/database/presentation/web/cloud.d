/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Pages of the cloud functions: database instances (system area), monitoring, advisors, workload management, calculation
/// views, data products, service bindings and the assistant (tenants). Every use case checks the rights itself.
module neko.services.database.presentation.web.cloud;

import neko.services.database.domain;
import neko.services.database.ports;
import neko.services.database.presentation.http.gate : currentPrincipal;
import neko.services.database.presentation.http.language : localized;
import neko.services.database.presentation.rest.cloud : CloudUseCases, requestBaseUrl;
import neko.services.database.presentation.web.page;
import std.algorithm : canFind, filter, map, max, maxElement;
import std.array : array, join;
import std.conv : to;
import std.exception : enforce;
import std.format : format;
import std.string : strip;
import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse, render;
import vibe.textfilter.urlencode : urlEncode;

@safe:

struct InstanceRow {
    InstanceInfo info;
    string status, performanceClass, fill;
}

struct AdviceRow {
    Recommendation r;
    string advisor, severity, color;
}

struct TileRow {
    string label, value, hint, icon;
}

/// One measured value over time, drawn as an SVG line by the server.
struct Spark {
    string label, points, last, highest;
}

struct ViewData {
    CalculationView view;
    string name, sql, error, filter, orderBy;
    string[] columns;
    string[][] rows;
}

final class CloudUi {
    private CloudUseCases cloud;
    private PageFrame frame;
    private ISqlUseCase sql;

    this(CloudUseCases cloud, PageFrame frame, ISqlUseCase sql) {
        this.cloud = cloud;
        this.frame = frame;
        this.sql = sql;
    }

    void register(URLRouter router) {
        router.get("/admin/instances", &instances);
        router.post("/admin/instances", &createInstance);
        router.get("/admin/instances/:name", &instance);
        router.post("/admin/instances/:name/update", &updateInstance);
        router.post("/admin/instances/:name/start", &startInstance);
        router.post("/admin/instances/:name/stop", &stopInstance);
        router.post("/admin/instances/:name/delete", &deleteInstance);

        router.get("/admin/monitoring", &monitoring);
        router.post("/admin/monitoring/settings", &traceSettings);
        router.post("/admin/monitoring/clear", &clearTraces);
        router.get("/admin/advisors", &advisors);
        router.post("/admin/advisors/run", &runAdvisors);
        router.get("/admin/workloads", &workloads);
        router.post("/admin/workloads/classes", &saveClass);
        router.post("/admin/workloads/classes/:name/delete", &deleteClass);
        router.post("/admin/workloads/mappings", &saveMapping);
        router.post("/admin/workloads/mappings/:name/delete", &deleteMapping);
        router.get("/admin/views", &views);
        router.get("/admin/views/:name/edit", &editView);
        router.get("/admin/views/:name", &view);
        router.post("/admin/views", &saveView);
        router.post("/admin/views/:name/delete", &deleteView);
        router.get("/admin/dataproducts", &products);
        router.post("/admin/dataproducts/:id/install", &installProduct);
        router.post("/admin/dataproducts/:id/uninstall", &uninstallProduct);
        router.get("/admin/bindings", &bindings);
        router.post("/admin/bindings", &createBinding);
        router.post("/admin/bindings/:name/delete", &deleteBinding);
        router.get("/admin/assistant", &assistant);
        router.post("/admin/assistant", &ask);
    }

    // ── instances (system area) ──

    private void instances(HTTPServerRequest req, HTTPServerResponse res) {
        frame.show(req, res, {
            auto rows = cloud.instances.listInstances(currentPrincipal()).map!(i => instanceRow(i)).array;
            auto page = frame.page(req, "Database instances", "instances",
                "An instance is a tenant with a size. Stopping it signs out all of its users and keeps the data.");
            res.render!("instances.dt", page, rows);
        });
    }

    private void createInstance(HTTPServerRequest req, HTTPServerResponse res) {
        frame.act(req, res, "/admin/instances", {
            InstanceSpec s;
            s.name = req.form.get("name", "");
            s.description = req.form.get("description", "");
            s.adminName = req.form.get("adminName", "");
            s.adminPassword = req.form.get("adminPassword", "");
            s.performanceClass = parseEnum!PerformanceClass(req.form.get("performanceClass", "memory"));
            s.memoryGb = number(req, "memoryGb");
            s.storageGb = number(req, "storageGb");
            s.nseEnabled = req.form.get("nseEnabled", "") == "1";
            s.ecnNodes = number(req, "ecnNodes");
            return "Instance " ~ cloud.instances.createInstance(currentPrincipal(), s).instance.name ~ " created";
        });
    }

    private void instance(HTTPServerRequest req, HTTPServerResponse res) {
        frame.show(req, res, {
            auto me = currentPrincipal();
            auto row = instanceRow(cloud.instances.getInstance(me, req.params["name"]));
            auto samples = cloud.instances.instanceMetrics(me, req.params["name"]);
            auto sparks = sparksOf(samples);
            auto advice = cloud.instances.instanceAdvisors(me, req.params["name"]).map!(r => adviceRow(r)).array;
            auto page = frame.page(req, "Database instance", "instances");
            res.render!("instance.dt", page, row, sparks, advice);
        });
    }

    private void updateInstance(HTTPServerRequest req, HTTPServerResponse res) {
        auto name = req.params["name"];
        frame.act(req, res, instancePath(name), {
            InstancePatch p;
            p.hasDescription = p.hasSizing = p.hasClass = p.hasNse = p.hasEcn = true;
            p.description = req.form.get("description", "");
            p.performanceClass = parseEnum!PerformanceClass(req.form.get("performanceClass", "memory"));
            p.memoryGb = number(req, "memoryGb");
            p.storageGb = number(req, "storageGb");
            p.nseEnabled = req.form.get("nseEnabled", "") == "1";
            p.ecnNodes = number(req, "ecnNodes");
            cloud.instances.updateInstance(currentPrincipal(), name, p);
            return "Instance " ~ name ~ " updated";
        });
    }

    private void startInstance(HTTPServerRequest req, HTTPServerResponse res) {
        auto name = req.params["name"];
        frame.act(req, res, instancePath(name), {
            cloud.instances.startInstance(currentPrincipal(), name);
            return "Instance " ~ name ~ " started";
        });
    }

    private void stopInstance(HTTPServerRequest req, HTTPServerResponse res) {
        auto name = req.params["name"];
        frame.act(req, res, instancePath(name), {
            cloud.instances.stopInstance(currentPrincipal(), name);
            return "Instance " ~ name ~ " stopped";
        });
    }

    private void deleteInstance(HTTPServerRequest req, HTTPServerResponse res) {
        auto name = req.params["name"];
        frame.act(req, res, "/admin/instances", {
            cloud.instances.deleteInstance(currentPrincipal(), name);
            return "Instance " ~ name ~ " deleted";
        });
    }

    // ── monitoring and advisors ──

    private void monitoring(HTTPServerRequest req, HTTPServerResponse res) {
        frame.show(req, res, {
            auto me = currentPrincipal();
            auto overview = cloud.monitoring.overview(me);
            TraceQuery q;
            q.kind = req.query.get("kind", "");
            q.text = req.query.get("text", "").strip;
            q.limit = 50;
            auto traces = cloud.monitoring.traces(me, q);
            auto access = cloud.monitoring.tableAccess(me);
            auto issues = cloud.monitoring.issueSummary(me);
            auto sparks = sparksOf(overview.samples ~ overview.current);
            auto page = frame.page(req, "Monitoring", "monitoring",
                "Figures since the start of the server. Traces are kept in memory and end with it.");
            res.render!("monitoring.dt", page, overview, traces, access, issues, sparks, q);
        });
    }

    private void traceSettings(HTTPServerRequest req, HTTPServerResponse res) {
        frame.act(req, res, "/admin/monitoring", {
            TraceSettings s;
            s.sqlTrace = req.form.get("sqlTrace", "") == "1";
            s.traceErrors = req.form.get("traceErrors", "") == "1";
            s.expensiveThresholdMs = number(req, "expensiveThresholdMs");
            s.maxEntries = number(req, "maxEntries");
            cloud.monitoring.configureTrace(currentPrincipal(), s);
            return "Settings saved";
        });
    }

    private void clearTraces(HTTPServerRequest req, HTTPServerResponse res) {
        frame.act(req, res, "/admin/monitoring", {
            cloud.monitoring.clearTraces(currentPrincipal());
            return "Traces cleared";
        });
    }

    private void advisors(HTTPServerRequest req, HTTPServerResponse res) {
        frame.show(req, res, {
            auto rows = cloud.advisors.recommendations(currentPrincipal()).map!(r => adviceRow(r)).array;
            auto page = frame.page(req, "Advisors", "advisors",
                "Advisors read statistics and the access to your tables. They only recommend and never change anything.");
            res.render!("advisors.dt", page, rows);
        });
    }

    private void runAdvisors(HTTPServerRequest req, HTTPServerResponse res) {
        frame.act(req, res, "/admin/advisors", () => cloud.advisors.runAdvisors(currentPrincipal(), null).length.to!string
                ~ " recommendations");
    }

    // ── workload management ──

    private void workloads(HTTPServerRequest req, HTTPServerResponse res) {
        frame.show(req, res, {
            auto me = currentPrincipal();
            auto classes = cloud.workloads.listClasses(me);
            auto fills = classes.map!(c => Json(["name": Json(c.name), "description": Json(c.description), "priority": Json(c.priority),
                    "timeout": Json(c.statementTimeoutSeconds), "memory": Json(c.statementMemoryLimitMb),
                    "total": Json(c.totalStatementLimit), "threads": Json(c.statementThreadLimit), "enabled": Json(c.enabled)]).toString).array;
            auto mappings = cloud.workloads.listMappings(me);
            auto page = frame.page(req, "Workload management", "workloads",
                "A workload class limits the statements of the users and roles that are mapped to it. 0 means no limit.");
            res.render!("workloads.dt", page, classes, fills, mappings);
        });
    }

    private void saveClass(HTTPServerRequest req, HTTPServerResponse res) {
        frame.act(req, res, "/admin/workloads", {
            WorkloadClass c;
            c.name = req.form.get("name", "");
            c.description = req.form.get("description", "");
            c.priority = number(req, "priority").to!int;
            c.statementTimeoutSeconds = number(req, "timeout");
            c.statementMemoryLimitMb = number(req, "memory");
            c.totalStatementLimit = number(req, "total");
            c.statementThreadLimit = number(req, "threads");
            c.enabled = req.form.get("enabled", "") == "1";
            return "Workload class " ~ cloud.workloads.saveClass(currentPrincipal(), c).name ~ " saved";
        });
    }

    private void deleteClass(HTTPServerRequest req, HTTPServerResponse res) {
        frame.act(req, res, "/admin/workloads", {
            cloud.workloads.deleteClass(currentPrincipal(), req.params["name"]);
            return "Workload class " ~ req.params["name"] ~ " deleted";
        });
    }

    private void saveMapping(HTTPServerRequest req, HTTPServerResponse res) {
        frame.act(req, res, "/admin/workloads", {
            auto m = WorkloadMapping(req.form.get("name", ""), req.form.get("workloadClass", ""), req.form.get("userName", "").strip,
                req.form.get("roleName", "").strip);
            return "Mapping " ~ cloud.workloads.saveMapping(currentPrincipal(), m).name ~ " saved";
        });
    }

    private void deleteMapping(HTTPServerRequest req, HTTPServerResponse res) {
        frame.act(req, res, "/admin/workloads", {
            cloud.workloads.deleteMapping(currentPrincipal(), req.params["name"]);
            return "Mapping " ~ req.params["name"] ~ " deleted";
        });
    }

    // ── calculation views ──

    private void views(HTTPServerRequest req, HTTPServerResponse res) {
        frame.show(req, res, {
            auto rows = cloud.views.listViews(currentPrincipal());
            auto page = frame.page(req, "Calculation views", "views",
                "A calculation view joins tables and aggregates measures by attributes. Queries run with your own table rights.");
            res.render!("views.dt", page, rows);
        });
    }

    private void view(HTTPServerRequest req, HTTPServerResponse res) {
        frame.show(req, res, {
            auto me = currentPrincipal();
            ViewData data;
            data.name = req.params["name"];
            data.view = cloud.views.getView(me, data.name);
            data.filter = req.query.get("filter", "").strip;
            data.orderBy = req.query.get("orderby", "").strip;
            auto q = CalcQuery(data.filter, data.orderBy, 200);
            try {
                data.sql = cloud.views.viewSql(me, data.name, q);
                auto r = cloud.views.queryView(me, data.name, q);
                data.columns = r.columns;
                foreach (row; r.rows)
                    data.rows ~= row.map!(v => isNull(v) ? "NULL" : valueText(v)).array;
            } catch (Exception e)
                data.error = localized(e.msg);
            auto page = frame.page(req, "Calculation view", "views");
            res.render!("view.dt", page, data);
        });
    }

    /// `-` stands for a new view: a name can't contain it.
    private void editView(HTTPServerRequest req, HTTPServerResponse res) {
        frame.show(req, res, {
            CalculationView v;
            immutable creating = req.params["name"] == "-";
            if (!creating)
                v = cloud.views.getView(currentPrincipal(), req.params["name"]);
            // one empty line more than there are, as a pattern for new ones
            v.joins ~= CalcJoin.init;
            v.attributes ~= CalcAttribute.init;
            v.measures ~= CalcMeasure.init;
            string[] aggregations = ["sum", "count", "avg", "min", "max", "countDistinct"];
            auto page = frame.page(req, creating ? "New calculation view" : "Edit calculation view", "views",
                "With joins, write columns as table.column or alias.column. Empty lines are ignored.");
            res.render!("view_edit.dt", page, v, creating, aggregations);
        });
    }

    private void saveView(HTTPServerRequest req, HTTPServerResponse res) {
        string target = "/admin/views";
        frame.act(req, res, target, {
            CalculationView v;
            v.name = req.form.get("name", "").strip;
            v.label = req.form.get("label", "").strip;
            v.description = req.form.get("description", "").strip;
            v.viewType = parseEnum!CalcViewType(req.form.get("viewType", "cube"));
            v.baseTable = req.form.get("baseTable", "").strip;
            v.baseAlias = req.form.get("baseAlias", "").strip;
            v.filter = req.form.get("filter", "").strip;
            auto left = column(req, "joinLeft"), right = column(req, "joinRight"), types = column(req, "joinType"),
                aliases = column(req, "joinAlias");
            foreach (i, table; column(req, "joinTable"))
                if (table.length)
                    v.joins ~= CalcJoin(table, at(aliases, i), at(types, i) == "left", at(left, i), at(right, i));
            auto labels = column(req, "attributeLabel");
            foreach (i, name; column(req, "attributeColumn"))
                if (name.length)
                    v.attributes ~= CalcAttribute(name, at(labels, i));
            auto measures = column(req, "measureLabel"), aggregations = column(req, "measureAggregation");
            foreach (i, name; column(req, "measureColumn"))
                if (name.length)
                    v.measures ~= CalcMeasure(name, parseEnum!Aggregation(at(aggregations, i)), at(measures, i));
            auto saved = cloud.views.saveView(currentPrincipal(), v);
            target = "/admin/views/" ~ urlEncode(saved.name);
            return "Calculation view " ~ saved.name ~ " saved";
        });
    }

    private void deleteView(HTTPServerRequest req, HTTPServerResponse res) {
        frame.act(req, res, "/admin/views", {
            cloud.views.deleteView(currentPrincipal(), req.params["name"]);
            return "Calculation view " ~ req.params["name"] ~ " deleted";
        });
    }

    // ── data products and bindings ──

    private void products(HTTPServerRequest req, HTTPServerResponse res) {
        frame.show(req, res, {
            auto rows = cloud.products.catalog(currentPrincipal());
            auto page = frame.page(req, "Data products", "dataproducts",
                "A data product is a set of ready-made tables. Installing copies them into this tenant.");
            res.render!("dataproducts.dt", page, rows);
        });
    }

    private void installProduct(HTTPServerRequest req, HTTPServerResponse res) {
        frame.act(req, res, "/admin/dataproducts", () => "Installed tables: "
                ~ cloud.products.install(currentPrincipal(), req.params["id"]).tables.join(", "));
    }

    private void uninstallProduct(HTTPServerRequest req, HTTPServerResponse res) {
        frame.act(req, res, "/admin/dataproducts", {
            cloud.products.uninstall(currentPrincipal(), req.params["id"]);
            return "Data product " ~ req.params["id"] ~ " removed";
        });
    }

    private void bindings(HTTPServerRequest req, HTTPServerResponse res) {
        showBindings(req, res, BindingResult.init, "");
    }

    /// The password is shown once, so the answer is the page itself and no redirect.
    private void createBinding(HTTPServerRequest req, HTTPServerResponse res) {
        BindingResult created;
        string error;
        try
            created = cloud.bindings.createBinding(currentPrincipal(), req.form.get("name", ""), req.form.get("application", ""),
                req.form.get("role", ""), requestBaseUrl(req, cloud.publicUrl));
        catch (Exception e)
            error = localized(e.msg);
        showBindings(req, res, created, error);
    }

    private void showBindings(HTTPServerRequest req, HTTPServerResponse res, BindingResult created, string error) {
        frame.show(req, res, {
            auto rows = cloud.bindings.listBindings(currentPrincipal());
            auto page = frame.page(req, "Service bindings", "bindings",
                "A binding gives an application its own technical user and the addresses of the APIs.");
            page.err = error.length ? error : page.err;
            res.render!("bindings.dt", page, rows, created);
        });
    }

    private void deleteBinding(HTTPServerRequest req, HTTPServerResponse res) {
        frame.act(req, res, "/admin/bindings", {
            cloud.bindings.deleteBinding(currentPrincipal(), req.params["name"]);
            return "Binding " ~ req.params["name"] ~ " deleted";
        });
    }

    // ── assistant ──

    private void assistant(HTTPServerRequest req, HTTPServerResponse res) {
        auto page = frame.page(req, "Assistant", "assistant",
            "The assistant works on this server by rules, without an external service. It acts with your own rights.");
        string[] examples = ["help", "status", "show tables", "run advisors", "how do I restore a backup?"];
        res.render!("assistant.dt", page, examples);
    }

    private void ask(HTTPServerRequest req, HTTPServerResponse res) {
        auto page = frame.page(req, "Assistant", "assistant");
        string question = req.form.get("message", "").strip;
        AssistantReply reply;
        string error;
        try
            reply = cloud.assistant.ask(currentPrincipal(), question);
        catch (Exception e)
            error = localized(e.msg);
        res.render!("assistant_reply.dt", page, question, reply, error);
    }
}

private:

string instancePath(string name) {
    return "/admin/instances/" ~ urlEncode(name);
}

InstanceRow instanceRow(InstanceInfo i) {
    auto d = i.instance;
    auto fill = Json(["description": Json(d.description), "performanceClass": Json(enumName(d.performanceClass)),
        "memoryGb": Json(d.memoryGb), "storageGb": Json(d.storageGb), "nseEnabled": Json(d.nseEnabled), "ecnNodes": Json(d.ecnNodes)]);
    return InstanceRow(i, enumName(i.status), enumName(d.performanceClass), fill.toString);
}

AdviceRow adviceRow(Recommendation r) {
    immutable colors = ["secondary", "azure", "orange", "red"];
    return AdviceRow(r, enumName(r.advisor), enumName(r.severity), colors[r.severity]);
}

size_t number(HTTPServerRequest req, string key) {
    auto text = req.form.get(key, "").strip;
    if (text.length == 0)
        return 0;
    try
        return text.to!size_t;
    catch (Exception)
        throw new Exception("Not a whole number: " ~ text);
}

string[] column(HTTPServerRequest req, string key) {
    return req.form.getAll(key).map!(v => v.strip).array;
}

string at(string[] values, size_t i) {
    return i < values.length ? values[i] : "";
}

enum sparkWidth = 240, sparkHeight = 48;

Spark[] sparksOf(const MetricSample[] samples) {
    static Spark spark(string label, double[] values, string unit = "") {
        if (values.length == 0)
            return Spark(label);
        immutable top = max(values.maxElement, 1e-9);
        string[] points;
        foreach (i, v; values)
            points ~= format("%.1f,%.1f", values.length == 1 ? sparkWidth : i * sparkWidth / double(values.length - 1),
                sparkHeight - 2 - v / top * (sparkHeight - 4));
        if (points.length == 1)
            points = "0" ~ points[0]["240.0".length .. $] ~ points;
        return Spark(label, points.join(" "), format("%.4g", values[$ - 1]) ~ unit, format("%.4g", values.maxElement) ~ unit);
    }

    return [
        spark("Statements", samples.map!(s => double(s.statements)).array),
        spark("Errors", samples.map!(s => double(s.errors)).array),
        spark("Average time", samples.map!(s => double(s.avgMs)).array, " ms"),
        spark("Memory of the tables", samples.map!(s => s.memoryBytes / 1024.0 / 1024).array, " MB"),
        spark("CPU", samples.map!(s => double(s.cpuPercent)).array, " %"),
    ];
}

unittest {
    MetricSample a, b;
    a.statements = 2;
    b.statements = 4;
    auto s = sparksOf([a, b])[0];
    assert(s.points == "0.0,24.0 240.0,2.0" && s.last == "4" && s.highest == "4");
    assert(sparksOf([a])[0].points == "0,2.0 240.0,2.0" && sparksOf(null)[0].points == "");
}
