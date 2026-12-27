module neko.service.i18n.controller;

import neko.service;

@safe:
void I18nHandler(scope HTTPServerRequest req, scope HTTPServerResponse res) {
    res.writeBody("I18nHandler response");
}