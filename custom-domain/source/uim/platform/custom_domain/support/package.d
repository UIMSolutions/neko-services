/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Shared by the adapters and the composition: Phobos, the JSON of vibe.d, and the stable, string based
/// building blocks of uim-framework. The framework is imported selectively: its typed ids and entity mixins
/// are being reworked upstream. The inner layers must not import this package.
module uim.platform.custom_domain.support;

public {
  import uim.platform.custom_domain.base;
  import uim.platform.custom_domain.support.files;
  import uim.platform.custom_domain.support.json;
  import uim.platform.custom_domain.support.logging;
  import uim.platform.custom_domain.support.random;
  import uim.platform.custom_domain.support.framework;
}
