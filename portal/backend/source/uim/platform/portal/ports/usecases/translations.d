/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.ports.usecases.translations;

import neko.services.portal;

mixin(ShowModule!());

@safe:

/// Translations of content texts.
interface IManageTranslationsUseCase : IManageResource!(PortalTranslation, TranslationId,
    CreateTranslationRequest, UpdateTranslationRequest) {
}
