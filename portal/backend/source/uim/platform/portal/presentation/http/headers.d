/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Security headers and header helpers shared by the HTTP adapters.
module uim.platform.portal.presentation.http.headers;

import vibe.http.server : HTTPServerResponse;

@safe:

/// tabler.io, its icons and htmx come from jsDelivr; no inline scripts are used.
enum contentSecurityPolicy = "default-src 'self'; script-src 'self' https://cdn.jsdelivr.net; "
  ~ "style-src 'self' 'unsafe-inline' https://cdn.jsdelivr.net; font-src 'self' https://cdn.jsdelivr.net data:; "
  ~ "img-src 'self' data:; connect-src 'self'; frame-ancestors 'none'; base-uri 'self'; form-action 'self'";

void setSecurityHeaders(HTTPServerResponse res, bool tls) {
  res.headers["X-Content-Type-Options"] = "nosniff";
  res.headers["X-Frame-Options"] = "DENY";
  res.headers["Referrer-Policy"] = "same-origin";
  res.headers["Content-Security-Policy"] = contentSecurityPolicy;
  if (tls)
    res.headers["Strict-Transport-Security"] = "max-age=31536000";
}

/// `attachment` with an ASCII fallback and the RFC 5987 UTF-8 name.
string contentDisposition(string fileName) pure {
  import std.format : format;

  string ascii;
  string encoded;
  foreach (char c; fileName) {
    ascii ~= (c >= 0x20 && c < 0x7f && c != '"' && c != '\\') ? c : '_';
    if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '.' || c == '-' || c == '_')
      encoded ~= c;
    else
      encoded ~= format("%%%02X", cast(ubyte) c);
  }
  return format(`attachment; filename="%s"; filename*=UTF-8''%s`, ascii, encoded);
}

///
unittest {
  assert(contentDisposition(`a"b.txt`) == `attachment; filename="a_b.txt"; filename*=UTF-8''a%22b.txt`);
  assert(contentDisposition("Ä.pdf") == `attachment; filename="__.pdf"; filename*=UTF-8''%C3%84.pdf`);
}
