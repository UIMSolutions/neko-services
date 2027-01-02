/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.ports.gateways.notifier;

import neko.services.logging.domain;

@safe:

struct DeliveryResult {
  bool success;
  string error;
}

/// Delivers alerts to a notification channel (e-mail, webhook, Slack).
interface INotifier {
  DeliveryResult deliver(const ref NotificationChannel channel, const ref Alert alert);
}
