module neko.services.database.presentation.http.gate;

import neko.services.database.ports;
import neko.services.database.domain.entities.user;
import neko.services.database.domain.types.network : IpNetwork, isAllowed;
import neko.services.database.presentation.http.language : bindLanguage, localized;
import std.algorithm : canFind, startsWith;
import std.conv : to;
import std.string : icmp, indexOf, strip;
import vibe.core.task : TaskLocal;
import vibe.http.common : HTTPMethod, HTTPStatusException;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import vibe.http.status : HTTPStatus;

import uim.core.mixins.version_ : ShowModule;
mixin(ShowModule!());

@safe:

private enum sessionCookie = "hdb_session";

/// Does the browser use HTTPS? A proxy knows better than the connection to it.
bool isSecure(HTTPServerRequest req) @safe {
    return req.headers.get("X-Forwarded-Proto", req.tls ? "https" : "http") == "https";
}

/// Name of the session cookie. Cookies do not know ports, and browsers do not let HTTP replace those of HTTPS: with one
/// name, nobody could sign in with HTTP after HTTPS.
string sessionCookieOf(HTTPServerRequest req) @safe {
    return isSecure(req) ? sessionCookie ~ "_https" : sessionCookie;
}

// Eine Verbindung bedient mehrere Anfragen im selben Task: das Gate setzt den Wert deshalb bei jeder Anfrage neu.
private TaskLocal!Principal requestPrincipal;

Principal currentPrincipal() @safe {
    return requestPrincipal;
}

private TaskLocal!string requestAddress;

/// IP-Adresse des Clients der laufenden Anfrage, wie sie das SecurityGate ermittelt hat.
string currentClientAddress() @safe {
    return requestAddress;
}

/// Für Adapter, die nicht durch das SecurityGate laufen.
void bindClientAddress(string address) @safe {
    requestAddress = address;
}

/// Für Adapter, die nicht durch das SecurityGate laufen: setzt die Identität des laufenden Tasks.
void bindPrincipal(Principal principal) @safe {
    requestPrincipal = principal;
}

/// Läuft vor allen Routen und ist standardmäßig geschlossen: frei ist nur, was in isPublicPath steht.
/// Das Cookie gilt nur für /admin, die REST-Routen akzeptieren nur Bearer-Tokens. Ein Browser kann sie also
/// nicht ungefragt mit seiner Sitzung aufrufen (CSRF).
final class SecurityGate {
    private IAccessUseCase access;
    private IpNetwork[] trustedProxies;
    /// Desktop: who has this cookie is the local user. There is no other way in.
    string localKey;
    Principal localUser;
    string defaultLanguage = "en";

    /// `trustedProxies`: Reverse-Proxys, deren X-Forwarded-For geglaubt wird. Ohne sie zählt nur die Adresse der
    /// Verbindung; sonst könnte jeder mit einem erfundenen Header die erlaubten Netze umgehen.
    this(IAccessUseCase access, IpNetwork[] trustedProxies = null) {
        this.access = access;
        this.trustedProxies = trustedProxies;
    }

    /// Muss als Erstes am Router registriert werden.
    void register(URLRouter router) {
        router.any("*", &gate);
    }

    private void gate(HTTPServerRequest req, HTTPServerResponse res) {
        bindLanguage(req, defaultLanguage);
        immutable admin = isAdminPath(req.requestPath.toString);
        auto token = admin ? req.cookies.get(sessionCookieOf(req), "") : bearerToken(req.headers.get("Authorization", ""));
        auto address = clientAddressOf(req.clientAddress.toAddressString, req.headers.get("X-Forwarded-For", ""),
            trustedProxies);
        requestAddress = address;
        auto principal = localKey.length == 0 ? access.authenticate(token, address)
            : admin && sameSecret(token, localKey) ? localUser : Principal.init;
        requestPrincipal = principal;

        // Das Limit für Anfragen ist wegen der Sicherungen hoch: das gilt nur für angemeldete Benutzer
        if (!principal.authenticated
            && !isAnonymousBodyAllowed(req.headers.get("Content-Length", ""), req.headers.get("Transfer-Encoding", "")))
            throw new HTTPStatusException(HTTPStatus.requestEntityTooLarge, "Request body too large");

        if (admin && req.method != HTTPMethod.GET && req.method != HTTPMethod.HEAD
            && !isSameOrigin(req.headers.get("Origin", ""), req.host, req.headers.get("Sec-Fetch-Site", "")))
            throw new HTTPStatusException(HTTPStatus.forbidden, "Cross-site request rejected");

        if (principal.authenticated || isPublicPath(req.requestPath.toString))
            return;
        if (admin && localKey.length == 0) {
            if (req.headers.get("HX-Request", "") == "true" && req.headers.get("HX-Boosted", "") != "true") {
                res.headers["HX-Redirect"] = "/admin/login"; // not into a part of the page
                res.statusCode = HTTPStatus.unauthorized;
                return res.writeBody("", "text/plain");
            }
            return res.redirect("/admin/login");
        }
        res.statusCode = HTTPStatus.unauthorized;
        res.headers["WWW-Authenticate"] = "Bearer";
        if (req.requestPath.toString.startsWith("/odata/")) { // Clients erwarten dort das OData-Fehlerformat
            res.headers["OData-Version"] = "4.0";
            res.writeBody(`{"error":{"code":"Unauthorized","message":"Authentication required"}}`, "application/json");
        } else
            res.writeJsonBody(["statusMessage": localized("Authentication required")]);
    }
}

/// Compares in constant time.
bool sameSecret(string a, string b) @safe {
    if (a.length != b.length)
        return false;
    uint difference;
    foreach (i; 0 .. a.length)
        difference |= a[i] ^ b[i];
    return difference == 0;
}

/// Adresse des Clients. Kommt die Verbindung von einem vertrauten Proxy, gilt der letzte Eintrag in
/// X-Forwarded-For, der kein vertrauter Proxy ist (von rechts gelesen: links kann der Client alles hineinschreiben).
string clientAddressOf(string peer, string forwardedFor, const IpNetwork[] trustedProxies) @safe {
    import std.algorithm : canFind;
    import std.array : split;
    import std.string : indexOf, strip;

    string clean(string a) {
        auto zone = a.indexOf('%'); // fe80::1%eth0
        return (zone >= 0 ? a[0 .. zone] : a).strip;
    }

    bool trusted(string a) {
        return trustedProxies.length && isAllowed(trustedProxies, a);
    }

    auto address = clean(peer);
    if (!trusted(address) || forwardedFor.strip.length == 0)
        return address;
    auto hops = forwardedFor.split(",");
    foreach_reverse (hop; hops) {
        auto candidate = clean(hop);
        if (!trusted(candidate))
            return candidate;
    }
    return clean(hops[0]);
}

bool isAdminPath(string path) @safe {
    return path == "/admin" || path.startsWith("/admin/");
}

bool isPublicPath(string path) @safe {
    if (["/", "/health", "/health/live", "/health/ready", "/api/v1/health", "/api/v1/auth/login", "/api/v1/info", "/admin/login",
            "/admin/language", "/ui5"].canFind(path))
        return true;
    if (path.startsWith("/assets/") || path.startsWith("/admin/enter/"))
        return true; // files in the program, looked up by exact name; the entry of the desktop checks its own key
    // Das Fiori-Frontend muss vor der Anmeldung laden. Die Datenablage liegt neben public/: dieser Bereich
    // darf deshalb nie aus sich herausführen, egal wie sich der Dateiserver verhält.
    return path.startsWith("/ui5/") && !path.canFind("..") && !path.canFind('\\') && !path.canFind('\0');
}

/// Ohne Anmeldung gibt es nur kleine Formulare: Anmeldung und Passwortfelder.
bool isAnonymousBodyAllowed(string contentLength, string transferEncoding) @safe {
    enum limit = 64 * 1024;
    if (transferEncoding.length)
        return false; // Länge unbekannt
    if (contentLength.length == 0)
        return true;
    try
        return contentLength.to!ulong <= limit;
    catch (Exception)
        return false;
}

/// Token aus einem Authorization-Header; leer, wenn es kein Bearer-Schema ist.
string bearerToken(string header) @safe {
    enum scheme = "bearer ";
    if (header.length <= scheme.length || icmp(header[0 .. scheme.length], scheme) != 0)
        return "";
    return header[scheme.length .. $].strip;
}

/// Schutz vor CSRF: Browser senden bei POST Origin und/oder Sec-Fetch-Site.
/// Fehlen beide, kommt die Anfrage nicht aus einem Browser (curl, Skripte).
bool isSameOrigin(string origin, string host, string fetchSite) @safe {
    if (fetchSite.length) // set by the browser itself; also right behind a proxy that changes the host
        return fetchSite == "same-origin" || fetchSite == "none";
    if (origin.length == 0)
        return true;
    auto scheme = origin.indexOf("://");
    return scheme >= 0 && icmp(origin[scheme + 3 .. $], host) == 0;
}

unittest {
    assert(isSameOrigin("", "h:1", ""));
    assert(isSameOrigin("http://h:1", "h:1", "same-origin"));
    assert(!isSameOrigin("https://evil.example", "h:1", ""));
    assert(!isSameOrigin("", "h:1", "cross-site"));
    assert(!isSameOrigin("https://a.example", "a.example", "same-site"));
    assert(isSameOrigin("https://approuter.example", "internal:8080", "same-origin"));
    assert(!isSameOrigin("null", "h:1", ""));

    assert(bearerToken("Bearer abc") == "abc" && bearerToken("bearer  abc ") == "abc");
    assert(bearerToken("Basic abc") == "" && bearerToken("Bearer ") == "" && bearerToken("") == "");

    assert(isAnonymousBodyAllowed("", "") && isAnonymousBodyAllowed("65536", ""));
    assert(!isAnonymousBodyAllowed("65537", "") && !isAnonymousBodyAllowed("", "chunked") && !isAnonymousBodyAllowed("x", ""));

    auto proxies = [IpNetwork.parse("10.0.0.5"), IpNetwork.parse("10.1.0.0/16")];
    assert(clientAddressOf("203.0.113.9", "1.2.3.4", proxies) == "203.0.113.9"); // nicht vertraut: Header zählt nicht
    assert(clientAddressOf("203.0.113.9", "1.2.3.4", null) == "203.0.113.9");
    assert(clientAddressOf("10.0.0.5", "198.51.100.7", proxies) == "198.51.100.7");
    assert(clientAddressOf("10.0.0.5", "6.6.6.6, 198.51.100.7, 10.1.2.3", proxies) == "198.51.100.7"); // links gefälscht
    assert(clientAddressOf("10.0.0.5", "", proxies) == "10.0.0.5");
    assert(clientAddressOf("10.0.0.5", "10.1.0.1, 10.1.0.2", proxies) == "10.1.0.1");
    assert(clientAddressOf("fe80::1%eth0", "", null) == "fe80::1");

    assert(isAdminPath("/admin") && isAdminPath("/admin/users"));
    assert(!isAdminPath("/administrator") && !isAdminPath("/sql"));
    assert(sameSecret("ab", "ab") && !sameSecret("ab", "ac") && !sameSecret("ab", "a"));
    assert(isPublicPath("/health/ready") && isPublicPath("/assets/console.js") && !isPublicPath("/assets"));
    assert(isPublicPath("/health") && !isPublicPath("/sql") && !isPublicPath("/admin") && !isPublicPath("/health/"));
    assert(isPublicPath("/ui5") && isPublicPath("/ui5/") && isPublicPath("/ui5/view/App.view.xml"));
    assert(!isPublicPath("/ui5/../../data/hdb-users.json") && !isPublicPath("/ui5x") && !isPublicPath("/ui5/a\\b"));
}
