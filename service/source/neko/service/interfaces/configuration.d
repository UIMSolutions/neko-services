module neko.service.interfaces.configuration;

import neko.service;

mixin(ShowModule!());

@safe:
interface IServiceConfiguration {
  string name();
  string description();
  string version_();
  string author();
  string license();
}