/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The running service: all adapters that answer requests, from the start to the orderly end. The programs server and
/// service use it, and so can any other D program that links the library:
///
/// ---
/// auto config = loadConfig();
/// config.port = 0; // any free port
/// auto host = new DatabaseHost(config);
/// host.start();
/// scope (exit) host.stop();
/// ---
module neko.services.database.composition.host;

import neko.services.database.base;
import neko.services.database.composition.container : DatabaseContainer;
import neko.services.database.composition.gateway : GatewayHealth, gatewayRoutes;
import neko.services.database.domain;
import neko.services.database.infrastructure.configuration : DatabaseConfig, loadConfig;
import neko.services.database.infrastructure.security : OpensslCredentialCrypto;
import neko.services.database.ports;
import neko.services.database.presentation;
import neko.services.database.presentation.http.gate : SecurityGate, currentPrincipal;
import neko.services.database.presentation.http.health : registerHealth;
import neko.services.database.presentation.http.responses : withSecurityHeaders, withTransportSecurity, writeErrorPage;
import core.time : MonoTime, msecs, seconds;
import std.exception : enforce;
import std.format : format;
import vibe.core.core : runTask, sleep;
import vibe.core.log : logError, logInfo, logWarn;
import vibe.http.fileserver : HTTPFileServerSettings, serveStaticFiles;
import vibe.http.router : URLRouter;
import vibe.http.server;
import vibe.stream.tls : createTLSContext, TLSContextKind;

@safe:

/// Is the web console part of this program?
version (HdbHeadless)
    enum bool hasConsole = false;
else
    enum bool hasConsole = true;

final class DatabaseHost {
    DatabaseContainer container; /// null in the mode gateway
    /// Desktop: who opens /admin/enter/<entryKey> is the local user.
    string entryKey;
    string localUserName = "local";
    private DatabaseConfig config;
    private ServerMode mode;
    private IHealthUseCase health;
    private HTTPListener[] listeners; // HTTP, HTTPS, both, or none next to a Unix socket
    private UnixServer unixServer;
    private bool listening;
    private size_t active; // requests without an answer yet

    this(DatabaseConfig config) {
        config.validate();
        this.config = config;
        mode = parseServerMode(config.mode);
        enforce(hasConsole || mode != ServerMode.desktop, "HDB_MODE: this program has no web console");
        if (mode == ServerMode.gateway)
            health = new GatewayHealth;
        else {
            container = new DatabaseContainer(config, mode);
            health = container.health;
        }
    }

    /// Listens for requests. They are answered when the event loop runs.
    void start() {
        scope (failure) // a port in use, a wrong certificate: give the storage back to the next server
        {
            closeListeners(); // not only one of the two
            if (container !is null)
                container.stop();
        }
        auto router = mode == ServerMode.gateway ? gatewayRoutes(config, health) : routes();
        router.rebuild(); // otherwise the first request waits for it, which can be longer than a health check does
        auto handler = mode == ServerMode.gateway ? &router.handleRequest : withSecurityHeaders(&router.handleRequest);
        if (config.usesHttp)
            listeners ~= listen(config.port, false, counted(handler));
        if (config.usesHttps)
            listeners ~= listen(config.httpsListenPort, true, counted(withTransportSecurity(handler, !config.usesHttp)));
        listening = true;
        if (container !is null)
            container.start();
        // Optional: local clients without TCP. Login and roles apply as they do over HTTP
        if (config.unixSocket.length && mode != ServerMode.gateway && mode != ServerMode.desktop) {
            unixServer = new UnixServer(config.unixSocket, [new UnixController(container.sql, container.access)]);
            unixServer.start();
        }
        string addresses;
        if (config.usesHttp)
            addresses ~= format(", http://%s:%s", config.host, port);
        if (config.usesHttps)
            addresses ~= format(", https://%s:%s", config.host, httpsPort);
        if (unixServer !is null)
            addresses ~= ", unix:" ~ config.unixSocket;
        logInfo("Ready: mode %s, storage %s%s", modeName(mode), container is null ? "none" : container.storage.kind, addresses);
    }

    /// The port in use, that of HTTP if it is on, otherwise that of HTTPS. It differs from the configured one if that is
    /// 0. Without both: 0.
    ushort port() @trusted {
        return listeners.length ? listeners[0].bindAddresses[0].port : 0;
    }

    /// The port of HTTPS in use; 0 if it is off.
    ushort httpsPort() @trusted {
        return config.usesHttps && listeners.length ? listeners[$ - 1].bindAddresses[0].port : 0;
    }

    private HTTPListener listen(ushort port, bool tls, HTTPServerRequestDelegate handler) {
        auto settings = new HTTPServerSettings;
        settings.port = port;
        settings.bindAddresses = [config.host];
        settings.maxRequestSize = config.maxRequestMb * 1024 * 1024; // uploaded backups; the gate limits anonymous requests
        settings.options &= ~HTTPServerOption.errorStackTraces;
        settings.errorPageHandler = (req, res, error) @safe => writeErrorPage(req, res, error);
        settings.serverString = null;
        if (tls) {
            settings.tlsContext = createTLSContext(TLSContextKind.server);
            settings.tlsContext.useCertificateChainFile(config.tlsCertFile);
            settings.tlsContext.usePrivateKeyFile(config.tlsKeyFile);
        }
        return listenHTTP(settings, handler);
    }

    private void closeListeners() {
        foreach (l; listeners)
            l.stopListening();
        listeners = null;
    }

    /// Ends in an orderly way: says "not ready", takes no new connections, finishes the running requests, closes the storage.
    void stop() {
        if (!listening)
            return;
        listening = false;
        health.drain();
        if (config.shutdownDelaySeconds > 0)
            sleep(config.shutdownDelaySeconds.seconds);
        closeListeners();
        if (unixServer !is null)
            unixServer.stop();
        immutable end = MonoTime.currTime + config.shutdownGraceSeconds.seconds;
        while (active > 0 && MonoTime.currTime < end)
            sleep(20.msecs);
        if (active > 0)
            logWarn("Stopped with %s unfinished requests", active);
        if (container !is null)
            container.stop();
    }

    private URLRouter routes() {
        auto router = new URLRouter;
        auto gate = new SecurityGate(container.sessions, parseNetworks(config.trustedProxyList));
        if (mode == ServerMode.desktop) {
            entryKey = (new OpensslCredentialCrypto).randomSecret;
            gate.localKey = entryKey;
            gate.localUser = Principal(localUserName, HdbRole.admin, true, defaultTenant);
        }
        gate.defaultLanguage = config.defaultLanguage;
        gate.register(router); // before all other routes
        registerHealth(router, health);
        Principal delegate() @safe current = () => currentPrincipal();
        if (mode != ServerMode.desktop) {
            registerServerInfo(router, mode);
            new SqlRestApi(container.sql).register(router);
            registerHdbRestApi(router, container.sql, container.access, container.backups, container.tenants,
                container.replication, current, container.logs, container.exchange);
            registerCloudRestApi(router, container.cloud, current);
            new CloudODataController(container.cloud, current).register(router); // before /odata/v4/*
            new ODataController(container.sql).register(router);
        }
        static if (hasConsole)
            registerConsole(router);
        // Optional Fiori frontend (SAP Fiori 3 / OpenUI5); on SAP BTP the approuter delivers it
        if (mode != ServerMode.desktop && config.frontendDir.length) {
            enforce(isDirectory(config.frontendDir), "HDB_FRONTEND_DIR: there is no directory " ~ config.frontendDir);
            router.get("/ui5", (HTTPServerRequest req, HTTPServerResponse res) { res.redirect("/ui5/"); });
            router.get("/ui5/*", serveStaticFiles(config.frontendDir, new HTTPFileServerSettings("/ui5")));
        }
        return router;
    }

    static if (hasConsole)
        private void registerConsole(URLRouter router) {
            import neko.services.database.presentation.web.assets : registerAssets;

            registerAssets(router);
            auto ui = new SqlAdminUi(container.sql, container.access, container.backups, container.tenants, container.replication);
            ui.exchange = container.exchange;
            ui.logs = container.logs;
            ui.cloud = container.cloud;
            ui.health = container.health;
            ui.singleTenant = mode != ServerMode.multi;
            ui.modeName = modeName(mode);
            ui.localKey = entryKey;
            ui.fiori = config.frontendDir.length > 0;
            ui.register(router);
        }

    private HTTPServerRequestDelegate counted(HTTPServerRequestDelegate handler) {
        return (HTTPServerRequest req, HTTPServerResponse res) @safe {
            active++;
            scope (exit)
                active--;
            handler(req, res);
        };
    }
}

/// Runs the host until SIGTERM or SIGINT. Returns the exit code of the process.
int runHost(DatabaseConfig config) @trusted {
    import core.stdc.signal : SIGINT, SIGTERM, signal;
    import core.sys.posix.signal : pthread_sigmask, sigaddset, sigemptyset, sigset_t, SIG_BLOCK, SIG_IGN, SIGPIPE;
    import eventcore.core : eventDriver;
    import vibe.core.core : disableDefaultSignalHandlers, exitEventLoop, runEventLoop;

    disableDefaultSignalHandlers(); // they end the loop at once, in the middle of answers
    signal(SIGPIPE, SIG_IGN);
    // Before the first thread starts, because threads inherit this: a thread that does not block SIGTERM would receive it
    // in place of the event loop, and the process would end at once
    sigset_t stops;
    sigemptyset(&stops);
    sigaddset(&stops, SIGTERM);
    sigaddset(&stops, SIGINT);
    pthread_sigmask(SIG_BLOCK, &stops, null);
    auto host = new DatabaseHost(config);
    host.start();
    bool stopping;
    typeof(eventDriver.signals.listen(0, null))[] listeners;
    foreach (number; [SIGTERM, SIGINT])
        listeners ~= eventDriver.signals.listen(number, (id, status, n) @safe nothrow {
            if (stopping) // asked twice: now
                return exitEventLoop();
            stopping = true;
            runTask(() nothrow @safe {
                try
                    host.stop();
                catch (Exception) { // ends anyway
                }
                exitEventLoop();
            });
        });
    scope (exit)
        foreach (l; listeners)
            eventDriver.signals.releaseRef(l);
    return runEventLoop();
}

/// Main program of server and service.
int runServer() {
    try
        return runHost(loadConfig());
    catch (Exception e) {
        logError("%s", e.msg);
        return 1;
    }
}

private bool isDirectory(string path) @trusted {
    import std.file : exists, isDir;

    return exists(path) && isDir(path);
}
