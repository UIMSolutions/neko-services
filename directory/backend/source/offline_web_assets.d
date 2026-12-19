/// Same-origin, compile-time assets: no npm/CDN or working-directory requirement.
module offline_web_assets;

import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;

void registerOfflineWebAssets(URLRouter router, string prefix) @safe {
    addAsset!("tabler.min.css", "text/css; charset=utf-8")(router, prefix);
    addAsset!("tabler.min.js", "application/javascript; charset=utf-8")(router, prefix);
    addAsset!("htmx.min.js", "application/javascript; charset=utf-8")(router, prefix);
    addAsset!("tabler-icons.min.css", "text/css; charset=utf-8")(router, prefix);
    addAsset!("tabler-icons.woff2", "font/woff2")(router, prefix);
    addAsset!("LICENSE.tabler", "text/plain; charset=utf-8")(router, prefix);
    addAsset!("LICENSE.htmx", "text/plain; charset=utf-8")(router, prefix);
    addAsset!("LICENSE.tabler-icons", "text/plain; charset=utf-8")(router, prefix);
}

private void addAsset(string name, string mime)(URLRouter router, string prefix) @safe {
    static immutable content = import("vendor/" ~ name);
    router.get(prefix ~ "/" ~ name, (HTTPServerRequest req, HTTPServerResponse res) @safe {
        res.headers["X-Content-Type-Options"] = "nosniff";
        res.headers["Cache-Control"] = "no-cache";
        res.writeBody(content, mime);
    });
}
