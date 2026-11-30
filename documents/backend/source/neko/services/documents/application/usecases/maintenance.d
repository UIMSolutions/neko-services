/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Periodic housekeeping (worker, no principal).
module neko.services.documents.application.usecases.maintenance;

import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.ports;

@safe:

class MaintenanceService : IMaintenanceUseCase {
  private IShareRepository shares;
  private IRefreshTokenRepository refreshTokens;

  this(IShareRepository shares, IRefreshTokenRepository refreshTokens) {
    this.shares = shares;
    this.refreshTokens = refreshTokens;
  }

  MaintenanceReport run() {
    MaintenanceReport report;
    auto now = nowMillis();
    foreach (tenant; shares.tenants())
      foreach (sh; shares.findAll(tenant))
        if (sh.status == ShareStatus.active && sh.isExpired(now)) {
          sh.status = ShareStatus.expired;
          sh.updatedAt = now;
          shares.save(sh);
          report.sharesExpired++;
        }
    // keep revoked tokens one day for reuse detection, then drop them
    foreach (tenant; refreshTokens.tenants())
      report.tokensRemoved += refreshTokens.removeWhere(tenant, (const ref RefreshToken t) =>
          t.expiresAt < now || (t.revoked && t.updatedAt + millisPerDay < now));
    return report;
  }
}
