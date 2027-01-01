/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The static files of the console. They are part of the program: nothing to install, and no request can leave the list.
module neko.services.database.presentation.web.assets;

import neko.services.database.domain.services.about : productVersion;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import vibe.http.status : HTTPStatus;

@safe:

private struct Asset {
    string path, type;
    immutable(ubyte)[] content;
}

private immutable(ubyte)[] bytes(string file)() @trusted {
    return cast(immutable(ubyte)[]) import(file);
}

void registerAssets(URLRouter router) {
    auto assets = [
        Asset("tabler.min.css", "text/css; charset=utf-8", bytes!"vendor/tabler.min.css"),
        Asset("tabler.min.js", "text/javascript; charset=utf-8", bytes!"vendor/tabler.min.js"),
        Asset("tabler-icons.min.css", "text/css; charset=utf-8", bytes!"vendor/tabler-icons.min.css"),
        Asset("fonts/tabler-icons.woff2", "font/woff2", bytes!"vendor/fonts/tabler-icons.woff2"),
        Asset("htmx.min.js", "text/javascript; charset=utf-8", bytes!"vendor/htmx.min.js"),
        Asset("console.css", "text/css; charset=utf-8", bytes!"console.css"),
        Asset("console.js", "text/javascript; charset=utf-8", bytes!"console.js"),
        Asset("logo.svg", "image/svg+xml", bytes!"logo.svg"),
    ];
    foreach (asset; assets)
        serve(router, asset);
}

private void serve(URLRouter router, Asset asset) {
    import std.digest.crc : crc32Of, crcHexString;

    immutable tag = `"` ~ crcHexString(crc32Of(asset.content)).idup ~ `"`;
    router.get("/assets/" ~ asset.path, (HTTPServerRequest req, HTTPServerResponse res) {
        res.headers["ETag"] = tag;
        res.headers["Cache-Control"] = "public, max-age=3600";
        if (req.headers.get("If-None-Match", "") == tag) {
            res.statusCode = HTTPStatus.notModified;
            return res.writeVoidBody();
        }
        res.writeBody(asset.content, asset.type);
    });
}
