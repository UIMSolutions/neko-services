/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Commands against a running server or service, over the typed REST client:
///   neko-database-cli [--server URL] [--user NAME] [--tenant NAME] health|sql|tables|export|import|backup|restore|…
module neko.services.database.presentation.cli.commands;

import neko.services.database.presentation.cli.cloud : render;
import neko.services.database.presentation.cli.console : ConsoleInput, readSecret;
import neko.services.database.presentation.cli.format : CliFormat, parseCliFormat;
import neko.services.database.presentation.cli.interfaces;
import neko.services.database.presentation.cli.shell : CliShell;
import neko.services.database.presentation.rest.client;
import neko.services.database.presentation.rest.models;

import std.algorithm : canFind, startsWith;
import std.array : join;
import std.conv : to;
import std.exception : enforce;
import std.file : exists, readText, write;
import std.path : baseName, extension;
import std.process : environment;
import std.string : indexOf, strip, toLower;
import vibe.data.json : Json, serializeToJson;

@safe:

private immutable commandNames = ["health", "sql", "tables", "export", "import", "backup", "restore", "tenants", "users",
    "whoami", "login", "logout"];

/// Options that take a value; all others are switches.
private immutable valueOptions = ["server", "user", "tenant", "format", "output", "table", "mode", "label", "admin",
    "role", "command", "file"];
private immutable switchOptions = ["json", "csv", "dry-run", "yes", "help", "continue-on-error"];
private immutable string[string] shortOptions;

shared static this() @trusted {
    import std.exception : assumeUnique;

    string[string] s = ["S": "server", "u": "user", "t": "tenant", "F": "format", "o": "output", "c": "command",
        "f": "file", "y": "yes", "h": "help", "k": "continue-on-error"];
    shortOptions = s.assumeUnique;
}

struct RemoteCommand {
    string[] words; /// command and its arguments
    string[string] options;
    string[] statements; /// from -c
    string[] files; /// from -f

    string option(string name, string fallback = "") const {
        if (auto v = name in options)
            return *v;
        return fallback;
    }

    bool has(string name) const {
        return (name in options) !is null;
    }

    string argument(size_t i, string what) const {
        enforce(words.length > i, "Missing " ~ what);
        return words[i];
    }
}

/// The arguments as a command for a server, or words.length == 0 if the first plain argument is no such command. Then
/// they are for the SQL shell (options.d).
RemoteCommand parseRemoteCommand(string[] args) {
    RemoteCommand c;
    string unknown;
    bool onlyWords;
    for (size_t i = 0; i < args.length; i++) {
        auto arg = args[i];
        if (onlyWords || arg == "-" || !arg.startsWith("-")) {
            if (c.words.length == 0 && !commandNames.canFind(arg))
                return RemoteCommand.init;
            c.words ~= arg;
            continue;
        }
        if (arg == "--") {
            onlyWords = true;
            continue;
        }
        string name, value;
        bool inline;
        if (arg.startsWith("--")) {
            name = arg[2 .. $];
            immutable eq = name.indexOf('=');
            if (eq >= 0) {
                value = name[eq + 1 .. $];
                name = name[0 .. eq];
                inline = true;
            }
        } else if (auto known = arg[1 .. $] in shortOptions)
            name = *known;
        if (valueOptions.canFind(name)) {
            if (!inline) {
                if (i + 1 >= args.length) {
                    if (unknown.length == 0)
                        unknown = "Option " ~ arg ~ " needs a value";
                    continue;
                }
                value = args[++i];
            }
            if (name == "command")
                c.statements ~= value;
            else if (name == "file")
                c.files ~= value;
            else
                c.options[name] = value;
        } else if (switchOptions.canFind(name) && !inline)
            c.options[name] = "true";
        else if (unknown.length == 0)
            unknown = "Unknown option: " ~ arg;
    }
    if (c.words.length == 0)
        return RemoteCommand.init;
    enforce(unknown.length == 0, unknown);
    return c;
}

string remoteUsage(string program) {
    return "Usage: " ~ program ~ ` [--server URL] [--user NAME] [--tenant NAME] COMMAND ...

Commands for a running server or service, over its REST interface:
  health [live|ready]                    state of the server; exit status 1 when it is down; no login
  sql [-c SQL]... [-f FILE]...           SQL shell, or run statements and exit
  tables [NAME]                          tables, or the columns of one table
  export [TABLE]... [--format json|yaml|csv] [--output FILE]
  import FILE [--format json|yaml|csv] [--table NAME] [--mode append|replace] [--dry-run]
  backup [list] | create [--label TEXT] | download NAME [--output FILE] | upload FILE | delete NAME --yes
  restore NAME --yes                     replaces all tables; the server keeps a safety backup
  users [list] | create NAME --role ROLE | delete NAME --yes
  tenants [list] | create NAME --admin NAME [--label TEXT] | enable NAME | disable NAME | delete NAME --yes
  whoami                                 user, tenant and rights
  login                                  prints a session token for HDB_TOKEN; end it with logout
  logout                                 ends the session in HDB_TOKEN

Options:
  -S, --server URL     address of the server (default: HDB_SERVER, then http://127.0.0.1:8080)
  -u, --user NAME      user (default: HDB_USER); the password comes from HDB_PASSWORD or is asked for
  -t, --tenant NAME    tenant of the user (default: HDB_TENANT, then default)
  -o, --output FILE    write to a file; an existing file is replaced only with --yes
      --json, --csv    output format of lists
  -y, --yes            confirm deleting, restoring and replacing
Error messages of the server come in the language of HDB_LANGUAGE or LANG (en, de, fr, ja).
Without a user, the session token in HDB_TOKEN is used. Passwords of new users come from HDB_NEW_PASSWORD or are
asked for. Every command works in the tenant of the login only.
`;
}

/// Connects, signs in if the command needs it, runs it and signs out again. Needs an event loop (HdbClient.run).
int runRemoteCommand(RemoteCommand c, ICliOutput output) {
    auto client = new HdbClient(c.option("server", environment.get("HDB_SERVER", "http://127.0.0.1:8080")),
        environment.get("HDB_TOKEN", ""));
    foreach (name; ["HDB_LANGUAGE", "LC_ALL", "LC_MESSAGES", "LANG"]) // as every command line program: ja_JP.UTF-8
        if (client.language.length == 0 && environment.get(name, "").length >= 2)
            client.language = environment.get(name)[0 .. 2];
    if (c.words[0] == "health")
        return showHealth(client, c, output);
    bool own;
    if (c.words[0] != "logout") {
        auto user = c.option("user", environment.get("HDB_USER", ""));
        if (user.length) {
            auto tenant = c.option("tenant", environment.get("HDB_TENANT", ""));
            client.login(tenant, user, secret("HDB_PASSWORD", "Password for " ~ user ~ (tenant.length ? "@" ~ tenant : "")));
            own = true;
        }
    }
    enforce(client.token.length, "Sign in with --user (and HDB_PASSWORD), or pass a session token in HDB_TOKEN");
    if (c.words[0] == "login") {
        enforce(own, "login needs --user or HDB_USER");
        output.write(client.token ~ "\n");
        return 0;
    }
    void signOff() {
        if (own)
            try
                client.logout();
            catch (Exception) { // the session ends by itself
            }
    }

    scope (exit)
        signOff();
    return execute(client, c, output);
}

/// Runs a command with a client that is signed in.
int execute(HdbClient client, RemoteCommand c, ICliOutput output) {
    void list(T)(T value, string[] columns) {
        output.write(render(serializeToJson(value), columns, listFormat(c)));
    }

    void confirm(string what) {
        enforce(c.has("yes"), what ~ " Repeat the command with --yes to confirm.");
    }

    void deliver(string content, string fileName) {
        auto target = c.option("output");
        if (target.length == 0) {
            output.write(content);
            return;
        }
        enforce(c.has("yes") || !exists(target), target ~ " exists. Repeat the command with --yes to replace it.");
        write(target, content);
        output.error("Written: " ~ target ~ "\n");
    }

    immutable verb = c.words.length > 1 ? c.words[1] : "list";
    switch (c.words[0]) {
    case "logout":
        client.logout();
        return 0;
    case "whoami":
        list(client.auth.me(), ["name", "tenant", "role", "permissions"]);
        return 0;
    case "sql":
        auto shell = new CliShell(new HdbSqlClient(client), output, parseCliFormat(listFormat(c)));
        shell.stopOnError = !c.has("continue-on-error");
        if (c.statements.length == 0 && c.files.length == 0) {
            auto input = new ConsoleInput;
            if (input.interactive)
                output.error("Connected to " ~ client.url ~ "\n");
            return shell.run(input);
        }
        bool ok = true;
        foreach (s; c.statements)
            if (ok || !shell.stopOnError)
                ok &= shell.runScript(s);
        foreach (f; c.files)
            if (ok || !shell.stopOnError)
                ok &= f == "-" ? shell.run(new ConsoleInput) == 0 : shell.command(`\i ` ~ f);
        shell.rollbackOpen();
        return ok ? 0 : 1;
    case "tables":
        if (c.words.length > 1)
            list(client.tables.info(c.words[1]).columns, ["name", "type", "rows", "mainRows", "deltaRows"]);
        else
            list(client.system.stats(), ["table", "storage", "rows", "deletedRows"]);
        return 0;
    case "export":
        auto format = c.option("format", formatOf(c.option("output"), "json"));
        auto file = client.data.exportTables(format, c.words[1 .. $].join(","));
        deliver(file.content, file.fileName);
        return 0;
    case "import":
        auto path = c.argument(1, "file");
        auto format = c.option("format", formatOf(path, ""));
        enforce(format.length, "Cannot tell the format from the file name; use --format json, yaml or csv");
        auto table = c.option("table");
        if (table.length == 0 && format == "csv")
            table = path.baseName(path.extension);
        auto mode = c.option("mode", "append");
        if (mode == "replace" && !c.has("dry-run"))
            confirm("This replaces the rows of the tables in the file.");
        auto report = client.data.importTables(format, readText(path), table, mode, c.has("dry-run"));
        list(report.tables, ["name", "created", "rows"]);
        if (report.dryRun)
            output.error("Dry run: nothing was changed.\n");
        return 0;
    case "backup":
        static immutable columns = ["name", "label", "created", "kind", "tables", "rows", "size", "readable"];
        switch (verb) {
        case "list":
            list(client.backups.list(), columns.dup);
            return 0;
        case "create":
            list([client.backups.create(c.option("label"))], columns.dup);
            return 0;
        case "download":
            auto b = client.backups.content(c.argument(2, "backup name"));
            deliver(b.content, b.name);
            return 0;
        case "upload":
            list([client.backups.upload(readText(c.argument(2, "file")))], columns.dup);
            return 0;
        case "delete":
            auto name = c.argument(2, "backup name");
            confirm("This deletes the backup " ~ name ~ ".");
            client.backups.remove(name);
            output.write("Deleted: " ~ name ~ "\n");
            return 0;
        default:
            throw new Exception("Unknown command: backup " ~ verb);
        }
    case "restore":
        auto name = c.argument(1, "backup name");
        confirm("This replaces all tables of the tenant with the backup " ~ name ~ ".");
        auto r = client.backups.restore(name);
        output.write("Restored: " ~ name ~ "\nPrevious state: " ~ r.safetyBackup.name ~ "\n");
        return 0;
    case "users":
        switch (verb) {
        case "list":
            list(client.users.list(), ["name", "role", "active", "tenant"]);
            return 0;
        case "create":
            auto name = c.argument(2, "user name");
            enforce(c.option("role").length, "Missing --role");
            list([client.users.create(name, secret("HDB_NEW_PASSWORD", "Password for the new user " ~ name),
                    c.option("role"))], ["name", "role", "active", "tenant"]);
            return 0;
        case "delete":
            auto name = c.argument(2, "user name");
            confirm("This deletes the user " ~ name ~ ".");
            client.users.remove(name);
            output.write("Deleted: " ~ name ~ "\n");
            return 0;
        default:
            throw new Exception("Unknown command: users " ~ verb);
        }
    case "tenants":
        static immutable columns = ["name", "label", "active", "users"];
        switch (verb) {
        case "list":
            list(client.tenants.list(), columns.dup);
            return 0;
        case "create":
            auto name = c.argument(2, "tenant name");
            enforce(c.option("admin").length, "Missing --admin");
            list([client.tenants.create(name, c.option("admin"), secret("HDB_NEW_PASSWORD",
                        "Password for the administrator " ~ c.option("admin")), c.option("label"))], columns.dup);
            return 0;
        case "enable", "disable":
            auto name = c.argument(2, "tenant name");
            string label;
            foreach (t; client.tenants.list())
                if (t.name == name)
                    label = t.label; // the update replaces the label too
            list([client.tenants.update(name, verb == "enable", label)], columns.dup);
            return 0;
        case "delete":
            auto name = c.argument(2, "tenant name");
            confirm("This deletes the tenant " ~ name ~ " with all its tables, users and backups.");
            client.tenants.remove(name);
            output.write("Deleted: " ~ name ~ "\n");
            return 0;
        default:
            throw new Exception("Unknown command: tenants " ~ verb);
        }
    default:
        throw new Exception("Unknown command: " ~ c.words[0]);
    }
}

private int showHealth(HdbClient client, RemoteCommand c, ICliOutput output) {
    auto h = client.health(c.words.length > 1 ? c.words[1] : "");
    if (listFormat(c) == "json")
        output.write(serializeToJson(h).toPrettyString ~ "\n");
    else {
        output.write("Status: " ~ h.status ~ "\nMode: " ~ h.mode ~ "\nStorage: " ~ h.storage ~ "\nVersion: " ~ h.version_
                ~ "\nUptime: " ~ h.uptimeSeconds.to!string ~ " s\n");
        foreach (check; h.checks)
            output.write("  " ~ check.name ~ ": " ~ check.status ~ (check.detail.length ? " (" ~ check.detail ~ ")" : "") ~ "\n");
    }
    return h.up ? 0 : 1;
}

/// table, json or csv. `--format` belongs to the file in export and import.
private string listFormat(RemoteCommand c) {
    if (c.has("json"))
        return "json";
    if (c.has("csv"))
        return "csv";
    return ["export", "import"].canFind(c.words[0]) ? "table" : c.option("format", "table");
}

private string formatOf(string fileName, string fallback) {
    switch (fileName.extension.toLower) {
    case ".json":
        return "json";
    case ".yaml", ".yml":
        return "yaml";
    case ".csv":
        return "csv";
    default:
        return fallback;
    }
}

private string secret(string variable, string prompt) {
    auto value = environment.get(variable, null);
    if (value is null)
        value = readSecret(prompt ~ ": ");
    enforce(value !is null, "No password: set " ~ variable ~ " or run on a terminal");
    return value;
}

unittest {
    import std.exception : assertThrown;

    auto c = parseRemoteCommand(["--server=http://x:1", "-u", "ada", "export", "orders", "items", "-o", "a.csv"]);
    assert(c.words == ["export", "orders", "items"] && c.option("server") == "http://x:1" && c.option("user") == "ada");
    assert(c.option("output") == "a.csv" && !c.has("yes"));
    assert(parseRemoteCommand(["sql", "-c", "SELECT 1", "-c", "SELECT 2"]).statements.length == 2);
    // Everything else is for the SQL shell: a directory, or only options
    assert(parseRemoteCommand(["data/acme"]).words.length == 0);
    assert(parseRemoteCommand(["--db", "x", "-c", "SELECT 1"]).words.length == 0);
    assert(parseRemoteCommand([]).words.length == 0);
    assertThrown(parseRemoteCommand(["tables", "--nope"]));
    assertThrown(parseRemoteCommand(["tables", "--server"]));
}
