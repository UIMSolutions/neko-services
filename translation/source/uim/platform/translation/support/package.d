/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Shared by the adapters and the composition: Phobos, the JSON of vibe.d, and the stable, string based
/// building blocks of uim-framework. The framework is imported selectively: its typed ids and entity mixins
/// are being reworked upstream. The inner layers must not import this package.
module uim.platform.translation.support;

public {
  import uim.platform.translation.base;
  import uim.platform.translation.support.files;
  import uim.platform.translation.support.json;
  import uim.platform.translation.support.logging;
  import uim.platform.translation.support.random;
  import uim.platform.translation.support.framework;
}
