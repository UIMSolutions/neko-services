module neko.service.i18n.de;

import neko.service;

@safe:
void DeI18nHandler(scope HTTPServerRequest req, scope HTTPServerResponse res) {
    res.writeBody("DeI18nHandler response");
}