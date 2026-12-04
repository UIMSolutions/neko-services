/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Texts of the web interface in English and German.
///
/// Add a language: add its code to `webLanguages` and a column to `texts`.
/// A key missing in a language falls back to English, then to the key itself.
module neko.services.directory.presentation.web.i18n;

import std.algorithm : canFind, map, sort, splitter;
import std.array : array;
import std.format : format;
import std.string : indexOf, strip, toLower;

@safe:

/// Supported languages: code and native name.
immutable string[2][] webLanguages = [["en", "English"], ["de", "Deutsch"]];

enum defaultWebLanguage = "en";

bool isWebLanguage(string code) {
  foreach (l; webLanguages)
    if (l[0] == code)
      return true;
  return false;
}

/// Best supported language of an Accept-Language header ("de-DE,de;q=0.9,en;q=0.8").
string languageFromAcceptHeader(string header) {
  struct Choice {
    string code;
    double q;
  }

  Choice[] choices;
  foreach (part; header.splitter(',')) {
    auto item = part.strip;
    double q = 1.0;
    auto semi = item.indexOf(';');
    if (semi >= 0) {
      auto param = item[semi + 1 .. $].strip;
      item = item[0 .. semi].strip;
      if (param.length > 2 && param[0 .. 2] == "q=") {
        try {
          import std.conv : to;

          q = param[2 .. $].to!double;
        } catch (Exception) {
          q = 0;
        }
      }
    }
    auto dash = item.indexOf('-');
    auto code = (dash >= 0 ? item[0 .. dash] : item).toLower;
    if (isWebLanguage(code) && q > 0)
      choices ~= Choice(code, q);
  }
  if (choices.length == 0)
    return defaultWebLanguage;
  return choices.sort!((a, b) => a.q > b.q).front.code;
}

/// Translator bound to one language; templates call `t("key")`.
struct Translator {
  string language = defaultWebLanguage;

  string t(string key) const {
    if (auto entry = key in texts) {
      if (auto text = language in *entry)
        return *text;
      if (auto text = defaultWebLanguage in *entry)
        return *text;
    }
    return key;
  }

  /// Translation with format arguments: tf("search.results", 3, "jane").
  string tf(Args...)(string key, Args args) const {
    try
      return format(t(key), args);
    catch (Exception)
      return t(key);
  }

  /// Native name of the current language.
  string languageName() const {
    foreach (l; webLanguages)
      if (l[0] == language)
        return l[1];
    return language;
  }
}

// ── texts ─────────────────────────────────────────────────────────────────

private immutable string[string][string] texts;

shared static this() @trusted {
  string[string][string] m;
  void add(string key, string en, string de) {
    m[key] = ["en": en, "de": de];
  }

  // application
  add("app.name", "Identity Directory", "Identitätsverzeichnis");
  add("app.tagline", "Self-service for your directory account", "Self-Service für Ihr Verzeichniskonto");

  // navigation
  add("nav.main", "Main navigation", "Hauptnavigation");
  add("nav.dashboard", "Dashboard", "Übersicht");
  add("nav.account", "My account", "Mein Konto");
  add("nav.profile", "Profile", "Profil");
  add("nav.settings", "Settings", "Einstellungen");
  add("nav.password", "Change password", "Passwort ändern");
  add("nav.notifications", "Notifications", "Benachrichtigungen");
  add("nav.directory", "Directory", "Verzeichnis");
  add("nav.search", "Search", "Suche");
  add("nav.support", "Support", "Unterstützung");
  add("nav.help", "Help", "Hilfe");
  add("nav.fiori", "Administration (Fiori)", "Verwaltung (Fiori)");
  add("nav.toggleLeft", "Show or hide the navigation", "Navigation ein- oder ausblenden");
  add("nav.toggleRight", "Show or hide the side panel", "Seitenleiste ein- oder ausblenden");
  add("nav.skip", "Skip to content", "Zum Inhalt springen");

  // header
  add("header.search", "Search users and groups…", "Benutzer und Gruppen suchen…");
  add("header.searchLabel", "Search", "Suchen");
  add("header.noResults", "No matches", "Keine Treffer");
  add("header.allResults", "Show all results", "Alle Ergebnisse anzeigen");
  add("header.notifications", "Notifications", "Benachrichtigungen");
  add("header.unread", "%s new", "%s neu");
  add("header.noNotifications", "Nothing new", "Nichts Neues");
  add("header.markRead", "Mark all as read", "Alle als gelesen markieren");
  add("header.showAll", "Show all", "Alle anzeigen");
  add("header.language", "Language", "Sprache");
  add("header.theme", "Switch light / dark", "Hell / dunkel umschalten");
  add("header.userMenu", "User menu", "Benutzermenü");

  // user panel
  add("user.profile", "Profile", "Profil");
  add("user.settings", "Settings", "Einstellungen");
  add("user.password", "Change password", "Passwort ändern");
  add("user.logout", "Sign out", "Abmelden");
  add("user.signedInAs", "Signed in as", "Angemeldet als");

  // right sidebar
  add("aside.title", "Side panel", "Seitenleiste");
  add("aside.account", "Account", "Konto");
  add("aside.activity", "Recent activity", "Letzte Aktivitäten");
  add("aside.noActivity", "No activity yet", "Noch keine Aktivitäten");
  add("aside.quickHelp", "Quick help", "Schnellhilfe");
  add("aside.close", "Close side panel", "Seitenleiste schließen");

  // login / logout
  add("login.title", "Sign in", "Anmelden");
  add("login.intro", "Sign in with your directory account.", "Melden Sie sich mit Ihrem Verzeichniskonto an.");
  add("login.tenant", "Tenant", "Mandant");
  add("login.tenantHint", "Leave empty for the default tenant.", "Leer lassen für den Standardmandanten.");
  add("login.userName", "User name", "Benutzername");
  add("login.password", "Password", "Passwort");
  add("login.submit", "Sign in", "Anmelden");
  add("login.failed", "Sign-in failed. Check the user name and password. After several failed attempts the account is locked.",
    "Anmeldung fehlgeschlagen. Prüfen Sie Benutzername und Passwort. Nach mehreren Fehlversuchen wird das Konto gesperrt.");
  add("login.loggedOut", "You have been signed out.", "Sie wurden abgemeldet.");
  add("login.expired", "Your session has expired. Please sign in again.", "Ihre Sitzung ist abgelaufen. Bitte melden Sie sich erneut an.");
  add("login.passwordChanged", "Your password has been changed. Please sign in with the new password.",
    "Ihr Passwort wurde geändert. Bitte melden Sie sich mit dem neuen Passwort an.");
  add("login.showPassword", "Show password", "Passwort anzeigen");

  // dashboard
  add("dashboard.title", "Dashboard", "Übersicht");
  add("dashboard.welcome", "Welcome, %s", "Willkommen, %s");
  add("dashboard.intro", "Manage your directory account: profile, password and settings.",
    "Verwalten Sie Ihr Verzeichniskonto: Profil, Passwort und Einstellungen.");
  add("dashboard.status", "Account status", "Kontostatus");
  add("dashboard.groups", "Groups", "Gruppen");
  add("dashboard.lastLogin", "Last sign-in", "Letzte Anmeldung");
  add("dashboard.passwordAge", "Password changed", "Passwort geändert");
  add("dashboard.never", "never", "nie");
  add("dashboard.recent", "Recent notifications", "Neueste Benachrichtigungen");
  add("dashboard.quickLinks", "Quick links", "Schnellzugriff");
  add("dashboard.mustChange", "Your password must be changed before you continue.",
    "Sie müssen Ihr Passwort ändern, bevor Sie fortfahren.");

  // profile
  add("profile.title", "Profile", "Profil");
  add("profile.intro", "Your data in the directory. An administrator maintains it.",
    "Ihre Daten im Verzeichnis. Sie werden von einer Administratorin oder einem Administrator gepflegt.");
  add("profile.userName", "User name", "Benutzername");
  add("profile.displayName", "Display name", "Anzeigename");
  add("profile.givenName", "Given name", "Vorname");
  add("profile.familyName", "Family name", "Nachname");
  add("profile.jobTitle", "Job title", "Position");
  add("profile.email", "E-mail", "E-Mail");
  add("profile.language", "Preferred language", "Bevorzugte Sprache");
  add("profile.timezone", "Time zone", "Zeitzone");
  add("profile.tenant", "Tenant", "Mandant");
  add("profile.status", "Status", "Status");
  add("profile.groups", "Groups", "Gruppen");
  add("profile.inherited", "Inherited (nested groups)", "Geerbt (verschachtelte Gruppen)");
  add("profile.noGroups", "Not a member of any group", "Kein Mitglied einer Gruppe");
  add("profile.policy", "Password policy", "Passwortrichtlinie");
  add("profile.policyDefault", "Tenant default", "Standard des Mandanten");
  add("profile.security", "Security", "Sicherheit");
  add("profile.notSet", "—", "—");

  // status values
  add("status.active", "Active", "Aktiv");
  add("status.inactive", "Inactive", "Inaktiv");
  add("status.locked", "Locked", "Gesperrt");
  add("status.staged", "Staged", "Vorbereitet");
  add("status.pending", "Pending", "Ausstehend");

  // settings
  add("settings.title", "Settings", "Einstellungen");
  add("settings.intro", "These settings apply to this browser.", "Diese Einstellungen gelten für diesen Browser.");
  add("settings.language", "Language", "Sprache");
  add("settings.languageHint", "Language of the web interface.", "Sprache der Weboberfläche.");
  add("settings.theme", "Appearance", "Darstellung");
  add("settings.themeLight", "Light", "Hell");
  add("settings.themeDark", "Dark", "Dunkel");
  add("settings.themeAuto", "As in the operating system", "Wie im Betriebssystem");
  add("settings.layout", "Layout", "Layout");
  add("settings.leftCollapsed", "Collapse the navigation", "Navigation einklappen");
  add("settings.rightOpen", "Show the side panel", "Seitenleiste anzeigen");
  add("settings.save", "Save settings", "Einstellungen speichern");
  add("settings.saved", "Settings saved.", "Einstellungen gespeichert.");

  // password
  add("password.title", "Change password", "Passwort ändern");
  add("password.intro", "Your new password must follow the password policy of your account. Recently used passwords are rejected.",
    "Ihr neues Passwort muss der Passwortrichtlinie Ihres Kontos entsprechen. Kürzlich verwendete Passwörter werden abgelehnt.");
  add("password.current", "Current password", "Aktuelles Passwort");
  add("password.new", "New password", "Neues Passwort");
  add("password.confirm", "Repeat new password", "Neues Passwort wiederholen");
  add("password.submit", "Change password", "Passwort ändern");
  add("password.mismatch", "The new passwords do not match.", "Die neuen Passwörter stimmen nicht überein.");
  add("password.same", "The new password must differ from the current one.", "Das neue Passwort muss sich vom aktuellen unterscheiden.");
  add("password.wrongCurrent", "The current password is not correct.", "Das aktuelle Passwort ist nicht korrekt.");
  add("password.rejected", "The new password was rejected:", "Das neue Passwort wurde abgelehnt:");
  add("password.required", "Fill in all fields.", "Bitte alle Felder ausfüllen.");
  add("password.mustChange", "Your password has expired or was reset. Choose a new password to continue.",
    "Ihr Passwort ist abgelaufen oder wurde zurückgesetzt. Wählen Sie ein neues Passwort, um fortzufahren.");
  add("password.tips", "Tips", "Tipps");
  add("password.tip1", "Use a long passphrase of several unrelated words.", "Verwenden Sie eine lange Passphrase aus mehreren unzusammenhängenden Wörtern.");
  add("password.tip2", "Do not reuse a password from another service.", "Verwenden Sie kein Passwort, das Sie bereits für einen anderen Dienst nutzen.");
  add("password.tip3", "A password manager helps you keep unique passwords.", "Ein Passwortmanager hilft Ihnen, eindeutige Passwörter zu verwalten.");
  add("password.strength", "Strength", "Stärke");
  add("password.weak", "weak", "schwach");
  add("password.fair", "fair", "mittel");
  add("password.good", "good", "gut");
  add("password.strong", "strong", "stark");

  // notifications
  add("notifications.title", "Notifications", "Benachrichtigungen");
  add("notifications.intro", "Events that concern your account, newest first.", "Ereignisse zu Ihrem Konto, die neuesten zuerst.");
  add("notifications.empty", "There are no notifications yet.", "Es gibt noch keine Benachrichtigungen.");
  add("notifications.from", "from %s", "von %s");
  add("notifications.new", "New", "Neu");
  add("notif.signIn", "Signed in", "Angemeldet");
  add("notif.signInFailed", "Failed sign-in attempt", "Fehlgeschlagener Anmeldeversuch");
  add("notif.passwordChanged", "Password changed", "Passwort geändert");
  add("notif.passwordReset", "Password reset by an administrator", "Passwort von der Administration zurückgesetzt");
  add("notif.passwordExpired", "Password expired", "Passwort abgelaufen");
  add("notif.locked", "Account locked", "Konto gesperrt");
  add("notif.unlocked", "Account unlocked", "Konto entsperrt");
  add("notif.groupJoined", "Added to group %s", "Zur Gruppe %s hinzugefügt");
  add("notif.groupLeft", "Removed from group %s", "Aus der Gruppe %s entfernt");
  add("notif.profileUpdated", "Profile updated", "Profil aktualisiert");
  add("notif.other", "Account event", "Kontoereignis");

  // search
  add("search.title", "Search", "Suche");
  add("search.intro", "Find users and groups of your tenant.", "Benutzer und Gruppen Ihres Mandanten finden.");
  add("search.placeholder", "Name, user name or e-mail", "Name, Benutzername oder E-Mail");
  add("search.submit", "Search", "Suchen");
  add("search.results", "%s results for “%s”", "%s Treffer für „%s“");
  add("search.none", "Nothing found for “%s”.", "Nichts gefunden für „%s“.");
  add("search.user", "User", "Benutzer");
  add("search.group", "Group", "Gruppe");
  add("search.hint", "Enter at least two characters.", "Geben Sie mindestens zwei Zeichen ein.");

  // help
  add("help.title", "Help", "Hilfe");
  add("help.intro", "Answers to common questions about your directory account.",
    "Antworten auf häufige Fragen zu Ihrem Verzeichniskonto.");
  add("help.q1", "How do I change my password?", "Wie ändere ich mein Passwort?");
  add("help.a1", "Open the user menu at the top right and choose “Change password”. Enter your current password once and the new password twice. The new password must follow your password policy, and recently used passwords are rejected.",
    "Öffnen Sie oben rechts das Benutzermenü und wählen Sie „Passwort ändern“. Geben Sie Ihr aktuelles Passwort einmal und das neue zweimal ein. Das neue Passwort muss Ihrer Passwortrichtlinie entsprechen; kürzlich verwendete Passwörter werden abgelehnt.");
  add("help.q2", "I forgot my password. What now?", "Ich habe mein Passwort vergessen. Was nun?");
  add("help.a2", "Ask your administrator to reset it. You then sign in with the temporary password and must choose a new one right away.",
    "Bitten Sie Ihre Administration, es zurückzusetzen. Sie melden sich dann mit dem vorläufigen Passwort an und müssen sofort ein neues wählen.");
  add("help.q3", "Why is my account locked?", "Warum ist mein Konto gesperrt?");
  add("help.a3", "After too many failed sign-in attempts the account is locked for a while, depending on the password policy. It unlocks itself after that time, or an administrator unlocks it.",
    "Nach zu vielen fehlgeschlagenen Anmeldeversuchen wird das Konto je nach Passwortrichtlinie für eine gewisse Zeit gesperrt. Danach wird es automatisch entsperrt, oder die Administration entsperrt es.");
  add("help.q4", "How do I change my name or e-mail address?", "Wie ändere ich meinen Namen oder meine E-Mail-Adresse?");
  add("help.a4", "Your profile is maintained by an administrator or comes from a provisioning system (SCIM). Contact your administrator for changes.",
    "Ihr Profil wird von der Administration gepflegt oder aus einem Provisionierungssystem (SCIM) übernommen. Wenden Sie sich für Änderungen an Ihre Administration.");
  add("help.q5", "What do the notifications show?", "Was zeigen die Benachrichtigungen?");
  add("help.a5", "Events about your account from the audit log: sign-ins, failed attempts, password changes, locks and group memberships. If you see a sign-in you do not recognise, change your password and inform your administrator.",
    "Ereignisse zu Ihrem Konto aus dem Audit-Protokoll: Anmeldungen, Fehlversuche, Passwortänderungen, Sperren und Gruppenmitgliedschaften. Wenn Sie eine Anmeldung sehen, die Sie nicht kennen, ändern Sie Ihr Passwort und informieren Sie Ihre Administration.");
  add("help.q6", "How do I switch the language or appearance?", "Wie wechsle ich Sprache oder Darstellung?");
  add("help.a6", "Use the language menu in the header, or open Settings from the user menu. There you can also choose light or dark mode and how the sidebars start.",
    "Verwenden Sie das Sprachmenü in der Kopfzeile oder öffnen Sie die Einstellungen im Benutzermenü. Dort wählen Sie auch den hellen oder dunklen Modus und wie die Seitenleisten starten.");
  add("help.shortcuts", "Keyboard shortcuts", "Tastenkürzel");
  add("help.keySearch", "Focus the search", "Suche fokussieren");
  add("help.keyLeft", "Show or hide the navigation", "Navigation ein- oder ausblenden");
  add("help.keyRight", "Show or hide the side panel", "Seitenleiste ein- oder ausblenden");
  add("help.contact", "Still need help?", "Noch Fragen?");
  add("help.contactText", "Contact your administrator or the IT service desk of your organisation.",
    "Wenden Sie sich an Ihre Administration oder den IT-Service-Desk Ihrer Organisation.");
  add("help.quick1", "Use the search in the header to find colleagues and groups.",
    "Mit der Suche in der Kopfzeile finden Sie Kolleginnen, Kollegen und Gruppen.");
  add("help.quick2", "The bell shows events about your account.", "Die Glocke zeigt Ereignisse zu Ihrem Konto.");
  add("help.quick3", "Press [ or ] to collapse the sidebars.", "Mit [ und ] klappen Sie die Seitenleisten ein.");
  add("help.more", "More help", "Mehr Hilfe");

  // errors and general
  add("error.title", "Something went wrong", "Etwas ist schiefgelaufen");
  add("error.notFound", "This page does not exist.", "Diese Seite existiert nicht.");
  add("error.forbidden", "The request could not be verified. Reload the page and try again.",
    "Die Anfrage konnte nicht bestätigt werden. Laden Sie die Seite neu und versuchen Sie es erneut.");
  add("error.back", "Back to the dashboard", "Zurück zur Übersicht");
  add("common.close", "Close", "Schließen");
  add("time.justNow", "just now", "gerade eben");
  add("time.minutes", "%s min ago", "vor %s Min.");
  add("time.hours", "%s h ago", "vor %s Std.");
  add("time.day", "1 day ago", "vor 1 Tag");
  add("time.days", "%s days ago", "vor %s Tagen");
  add("common.footer", "Identity Directory Service", "Identitätsverzeichnis-Dienst");

  texts = (() @trusted => cast(immutable) m)();
}

///
unittest {
  assert(Translator("de").t("nav.help") == "Hilfe");
  assert(Translator("en").t("nav.help") == "Help");
  assert(Translator("fr").t("nav.help") == "Help"); // fallback to English
  assert(Translator("en").t("no.such.key") == "no.such.key");
  assert(Translator("de").tf("search.results", 3, "x") == "3 Treffer für „x“");
  assert(languageFromAcceptHeader("de-DE,de;q=0.9,en;q=0.8") == "de");
  assert(languageFromAcceptHeader("fr-FR,en;q=0.5,de;q=0.7") == "de");
  assert(languageFromAcceptHeader("") == "en");
}
