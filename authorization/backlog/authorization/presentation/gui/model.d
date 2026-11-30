module neko.services.authorization.presentation.gui.model;

import neko.services.authorization;

mixin(ShowModule!());

@safe:

class AuthorizationGuiModel {
  string windowTitle() const {
    return "Authorization Management GUI";
  }
}
