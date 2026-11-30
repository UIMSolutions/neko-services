/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.domain.ports.repositories.translations;
// import neko.services.portal.domain.entities.translation;
// import neko.services.portal.domain.types;
import neko.services.portal;

mixin(ShowModule!());

@safe:
/// Port: outgoing — translation persistence.
interface ITranslationRepository {
  bool existsById(TranslationId id);
  Translation findById(TranslationId id);

  Translation[] findByResource(string resourceType, string resourceId, string language = "");
  Translation[] findByLanguage(TenantId tenantId, string language, size_t offset = 0, size_t limit = 100);

  void save(Translation translation);
  void update(Translation translation);
  void remove(TranslationId id);
  void removeByResource(string resourceType, string resourceId);
}
