/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Active HTTP health probes (vibe.d HTTP client, runs inside the calling fiber).
module neko.monitoring.infrastructure.clients.prober;

import core.time : MonoTime, seconds;
import std.algorithm : min;
import std.string : toUpper;
import vibe.http.client : HTTPClientRequest, HTTPClientResponse, HTTPClientSettings, requestHTTP;
import vibe.http.common : HTTPMethod;
import neko.monitoring.ports.gateways;

@safe:

/// Bytes of the response body kept for "expectedResponseContains".
enum size_t maxProbeBody = 64 * 1024;

class HttpProber : IHttpProber {
  ProbeOutcome probe(string method, string url, int timeoutSeconds) @trusted nothrow {
    ProbeOutcome o;
    auto started = MonoTime.currTime;
    try {
      auto settings = new HTTPClientSettings;
      settings.connectTimeout = timeoutSeconds.seconds;
      settings.readTimeout = timeoutSeconds.seconds;
      requestHTTP(url, (scope HTTPClientRequest req) {
        req.method = method.toUpper == "HEAD" ? HTTPMethod.HEAD : HTTPMethod.GET;
        req.headers["User-Agent"] = "neko-monitoring-probe/2.0";
        req.headers["Accept"] = "*/*";
      }, (scope HTTPClientResponse res) {
        o.reached = true;
        o.statusCode = res.statusCode;
        // Obtain the reader exactly once: once the body is consumed vibe.d finalizes
        // the response and any further bodyReader / dropBody call is an AssertError
        // that would terminate the process. An unread rest is discarded by vibe.d
        // (it disconnects), so a body larger than maxProbeBody is harmless.
        bool mayHaveBody = method.toUpper != "HEAD" && res.statusCode >= 200
          && res.statusCode != 204 && res.statusCode != 304;
        if (mayHaveBody) {
          auto reader = res.bodyReader;
          auto buffer = new ubyte[maxProbeBody];
          size_t got;
          while (got < buffer.length && !reader.empty) {
            auto chunk = min(reader.leastSize, buffer.length - got);
            if (chunk == 0)
              break;
            reader.read(buffer[got .. got + chunk]);
            got += chunk;
          }
          o.body = cast(string) buffer[0 .. got].idup;
        }
      }, settings);
    } catch (Exception e) {
      o.reached = false;
      o.error = e.msg;
    }
    o.responseTimeMs = cast(int)(MonoTime.currTime - started).total!"msecs";
    return o;
  }
}
