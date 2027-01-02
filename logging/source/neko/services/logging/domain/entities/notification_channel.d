/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.domain.entities.notification_channel;

import neko.services.logging.domain.entities.base;
import neko.services.logging.domain.enumerations;
import neko.services.logging.domain.types;

@safe:

/// Target that alerts are delivered to.
struct NotificationChannel {
  mixin TenantScoped!NotificationChannelId;

  string name;
  string description;
  ChannelType channelType = ChannelType.email;
  ChannelState state = ChannelState.active;
  string[] emailRecipients;
  string emailSubjectPrefix = "[Logging]";
  /// webhook / slack incoming webhook URL
  string url;
  /// shared secret sent as X-Signature (HMAC-SHA256 of the body); write-only
  string secret;
  string slackChannel;
  string lastError;
  long lastDeliveryAt;
}
