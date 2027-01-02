/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Concrete repository implementations (driven adapters of the repository ports).
module neko.services.authentication.persistence.repositories;

public:
  import neko.services.authentication.persistence.repositories.users;
  import neko.services.authentication.persistence.repositories.groups;
  import neko.services.authentication.persistence.repositories.applications;
  import neko.services.authentication.persistence.repositories.policies;
  import neko.services.authentication.persistence.repositories.risk_rules;
  import neko.services.authentication.persistence.repositories.idp_configs;
  import neko.services.authentication.persistence.repositories.sessions;
  import neko.services.authentication.persistence.repositories.tokens;

