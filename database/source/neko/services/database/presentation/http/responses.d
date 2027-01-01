/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// What all answers have in common: security headers and the form of errors.
module neko.services.database.presentation.http.responses;

import std.algorithm : canFind, startsWith;
import std.array : replace;
import vibe.data.json : Json;
import vibe.http.server : HTTPServerErrorInfo, HTTPServerRequest, HTTPServerRequestDelegate, HTTPServerResponse;

@safe:

/// The pages load everything from this server and run no inline scripts.
enum contentSecurityPolicy = "default-src 'self'; img-src 'self' data:; object-src 'none'; base-uri 'none'; "
    ~ "form-action 'self'; frame-ancestors 'none'";

HTTPServerRequestDelegate withSecurityHeaders(HTTPServerRequestDelegate handler) {
    return (HTTPServerRequest req, HTTPServerResponse res) @safe {
        res.headers["X-Content-Type-Options"] = "nosniff";
        res.headers["Referrer-Policy"] = "same-origin";
        // the optional Fiori frontend loads its library from elsewhere and brings its own rules
        if (!req.requestPath.toString.startsWith("/ui5")) {
            res.headers["Content-Security-Policy"] = contentSecurityPolicy;
            res.headers["X-Frame-Options"] = "DENY";
        }
        if (req.requestPath.toString.startsWith("/admin"))
            res.headers["Cache-Control"] = "no-store";
        handler(req, res);
    };
}

/// For answers over HTTPS. Where HTTPS is the only way, browsers remember that. Where HTTP is on as well they must forget
/// it: the rule holds for all ports of a host, so they would try HTTPS on the port of HTTP.
HTTPServerRequestDelegate withTransportSecurity(HTTPServerRequestDelegate handler, bool httpsOnly) {
    return (HTTPServerRequest req, HTTPServerResponse res) @safe {
        res.headers["Strict-Transport-Security"] = httpsOnly ? "max-age=31536000" : "max-age=0";
        handler(req, res);
    };
}

/// Errors that no controller has answered. Never with a stack trace.
void writeErrorPage(HTTPServerRequest req, HTTPServerResponse res, HTTPServerErrorInfo error) {
    auto message = error.code >= 500 ? "Internal error" : error.message;
    auto path = req.requestPath.toString;
    if (!path.startsWith("/admin") || req.headers.get("Accept", "").canFind("application/json"))
        return res.writeJsonBody(Json(["statusMessage": Json(message)]));
    auto safe_ = message.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;");
    res.writeBody("<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\"><title>Error</title>"
            ~ "<link rel=\"stylesheet\" href=\"/assets/tabler.min.css\"></head><body><main class=\"container py-5\"><h1>" ~ safe_
            ~ "</h1><a href=\"/admin\">NEKO Database</a></main></body></html>", "text/html; charset=utf-8");
}
