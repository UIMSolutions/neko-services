/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Creates the adapters and connects them: the composition root, also for programs that embed the library.
module uim.platform.custom_domain.composition;

public {
  import uim.platform.custom_domain.composition.container;
  import uim.platform.custom_domain.composition.security;
  import uim.platform.custom_domain.composition.host;
  import uim.platform.custom_domain.composition.desktop;
}
