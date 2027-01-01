/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// tabler.io, htmx (public/vendor) and the console's own files, embedded in the executable:
/// the console needs neither a CDN nor files next to the binary.
module uim.platform.custom_domain.presentation.web.assets;

import std.string : representation;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import vibe.stream.memory : createMemoryStream;
import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure.configuration;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

struct Asset {
  string contentType;
  immutable(ubyte)[] content;
  immutable(ubyte)[] compressed; /// gzip
}

private Asset embedded(string file, string contentType)() {
  static immutable string text = import(file);
  return Asset(contentType, text.representation, gzip(text.representation));
}

private immutable(ubyte)[] gzip(immutable(ubyte)[] data) @trusted {
  import std.zlib : Compress, HeaderFormat;

  auto c = new Compress(9, HeaderFormat.gzip);
  auto head = cast(immutable(ubyte)[]) c.compress(data);
  return head ~ cast(immutable(ubyte)[]) c.flush;
}

class WebAssets {
  protected Asset[string] files;
  /// Part of every asset URL, so browsers may cache the files for ever.
  string revision;

  this() {
    import std.digest : LetterCase, toHexString;
    import std.digest.sha : SHA256;

    files["tabler.min.css"] = embedded!("vendor/tabler/tabler.min.css", "text/css; charset=UTF-8");
    files["tabler.min.js"] = embedded!("vendor/tabler/tabler.min.js", "text/javascript; charset=UTF-8");
    files["htmx.min.js"] = embedded!("vendor/htmx/htmx.min.js", "text/javascript; charset=UTF-8");
    files["icons.svg"] = embedded!("vendor/icons/icons.svg", "image/svg+xml");
    files["console.css"] = embedded!("console.css", "text/css; charset=UTF-8");
    files["console.js"] = embedded!("console.js", "text/javascript; charset=UTF-8");
    SHA256 hash;
    foreach (name; files.keys.sort)
      hash.put(files[name].content);
    revision = toHexString!(LetterCase.lower)(hash.finish)[0 .. 12].idup;
  }

  void serve(HTTPServerRequest req, HTTPServerResponse res) {
    auto file = req.params.get("file", "") in files;
    if (file is null)
      return res.writeBody("Not found", 404, "text/plain; charset=UTF-8");
    res.headers["Cache-Control"] = "public, max-age=31536000, immutable";
    res.headers["X-Content-Type-Options"] = "nosniff";
    res.headers["Vary"] = "Accept-Encoding";
    if (!req.headers.get("Accept-Encoding", "").canFind("gzip"))
      return res.writeBody(file.content, file.contentType);
    res.headers["Content-Encoding"] = "gzip";
    res.headers["Content-Type"] = file.contentType;
    // not set by writeRawBody; without it the browser waits for the end of the connection
    res.headers["Content-Length"] = file.compressed.length.to!string;
    res.writeRawBody(createMemoryStream((() @trusted => cast(ubyte[]) file.compressed)(), false));
  }
}

///
unittest {
  import std.zlib : HeaderFormat, UnCompress;

  auto a = new WebAssets;
  assert(a.revision.length == 12 && "htmx.min.js" in a.files);
  auto css = a.files["console.css"];
  assert(css.compressed.length < css.content.length);
  auto back = (() @trusted {
    auto u = new UnCompress(HeaderFormat.gzip);
    return cast(const(ubyte)[]) u.uncompress(css.compressed) ~ cast(const(ubyte)[]) u.flush;
  })();
  assert(back == css.content);
}
