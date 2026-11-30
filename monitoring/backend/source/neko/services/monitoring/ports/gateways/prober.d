/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.monitoring.ports.gateways.prober;

public import neko.monitoring.domain.services.health_evaluator : ProbeOutcome;

@safe:

/// Executes active HTTP health probes.
interface IHttpProber {
  /// Request `url`; never throws (failures are reported in the outcome).
  ProbeOutcome probe(string method, string url, int timeoutSeconds);
}
