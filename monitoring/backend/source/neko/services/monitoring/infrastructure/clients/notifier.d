/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Delivers alerts to webhooks and Slack (asynchronously, in a vibe.d task).
/// E-mail delivery is logged only: bind an SMTP relay / SAP Alert Notification
/// service and implement INotifier to send real mail.
module neko.monitoring.infrastructure.clients.notifier;

import std.algorithm : startsWith;
import std.array : join;
import std.digest : toHexString, LetterCase;
import core.time : seconds;
import vibe.core.core : runTask;
import vibe.core.log;
import vibe.data.json;
import vibe.http.client : requestHTTP, HTTPClientRequest, HTTPClientResponse;
import vibe.http.common : HTTPMethod;
import neko.monitoring.domain;
import neko.monitoring.ports.gateways;
import neko.monitoring.infrastructure.security.crypto : hmacSha256;

@safe:

class HttpNotifier : INotifier {
  DeliveryResult deliver(const ref NotificationChannel channel, const ref Alert alert) @trusted {
    final switch (channel.channelType) {
    case ChannelType.email:
      logInfo("alert %s → e-mail %s: %s %s", alert.id.value, channel.emailRecipients.join(", "),
          channel.emailSubjectPrefix, alert.message);
      return DeliveryResult(true, "");
    case ChannelType.webhook:
      return post(channel.url, webhookBody(alert).toString, channel.secret);
    case ChannelType.slack:
      return post(channel.url, slackBody(channel, alert).toString, "");
    }
  }

  static Json webhookBody(const ref Alert alert) @trusted {
    auto j = Json.emptyObject;
    j["type"] = "alert";
    j["id"] = alert.id.value;
    j["tenantId"] = alert.tenantId.value;
    j["ruleId"] = alert.ruleId.value;
    j["ruleName"] = alert.ruleName;
    j["severity"] = cast(string) alert.severity;
    j["state"] = cast(string) alert.state;
    j["message"] = alert.message;
    j["source"] = cast(string) alert.source;
    j["resourceId"] = alert.resourceId.value;
    j["checkId"] = alert.checkId.value;
    j["metricName"] = alert.metricName;
    j["currentValue"] = alert.currentValue;
    j["thresholdValue"] = alert.thresholdValue;
    j["occurrences"] = alert.occurrences;
    j["triggeredAt"] = alert.triggeredAt;
    return j;
  }

  static Json slackBody(const ref NotificationChannel channel, const ref Alert alert) @trusted {
    auto j = Json.emptyObject;
    j["text"] = ":rotating_light: *" ~ cast(string) alert.severity ~ "* " ~ alert.message;
    if (channel.slackChannel.length > 0)
      j["channel"] = channel.slackChannel;
    return j;
  }

  private DeliveryResult post(string url, string body, string secret) @trusted {
    if (!url.startsWith("http://") && !url.startsWith("https://"))
      return DeliveryResult(false, "invalid URL");
    string signature;
    if (secret.length > 0)
      signature = "sha256=" ~ toHexString!(LetterCase.lower)(
          hmacSha256(cast(const(ubyte)[]) secret, cast(const(ubyte)[]) body)).idup;

    runTask(() nothrow {
      try {
        requestHTTP(url, (scope HTTPClientRequest req) {
          req.method = HTTPMethod.POST;
          req.headers["Content-Type"] = "application/json";
          req.headers["User-Agent"] = "neko-monitoring-alerts/2.0";
          if (signature.length > 0)
            req.headers["X-Signature"] = signature;
          req.writeBody(cast(const(ubyte)[]) body);
        }, (scope HTTPClientResponse res) {
          if (res.statusCode >= 300)
            logWarn("alert delivery to %s failed: HTTP %d", url, res.statusCode);
          res.dropBody();
        });
      } catch (Exception e) {
        logWarn("alert delivery to %s failed: %s", url, e.msg);
      }
    });
    return DeliveryResult(true, "");
  }
}
