/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Typed client of a running server or service, for D programs and the command line:
///
///   auto client = new TranslationClient("https://translation.example.com");
///   client.login("admin", password);
///   foreach (p; client.api.projects.list("status eq 'active'").items)
///     writeln(p.name);
///   writeln(client.api.translate(TextsBody("en", "de", ["Save"])).translations[0].translatedText);
///
/// Certificates of HTTPS servers are verified against the authorities of the system or ClientOptions.caFile
/// (vibe.d alone would accept every certificate). Redirects are not followed: they could lead the token elsewhere.
module uim.platform.translation.presentation.rest.client;

import core.time : Duration, seconds;
import vibe.data.json : Json, parseJsonString;
import vibe.http.client : HTTPClientRequest, HTTPClientSettings, requestHTTP;
import vibe.http.common : HTTPMethod;
import vibe.inet.url : URL;
import vibe.stream.operations : readAllUTF8;
import vibe.stream.tls : TLSContext, TLSPeerValidationMode;
import vibe.web.common : RestException;
import vibe.web.rest : RestInterfaceClient, RestInterfaceSettings;
import uim.platform.translation.base;
import uim.platform.translation.domain.enumerations.exchange : DataFormat;
import uim.platform.translation.presentation.rest.api;
import uim.platform.translation.presentation.rest.types;

mixin(ShowModule!());

@safe:

struct ClientOptions {
  string token; /// instead of a login
  string tenant; /// of the login; "" = the provider tenant
  string language; /// Accept-Language of the messages
  string caFile; /// PEM file with the trusted authorities; "" = those of the system
  string restPath = "/api/v1/translation";
  Duration timeout = 30.seconds;
}

/// The authorities that the system trusts; "" if there is no such file.
string systemAuthorities() @trusted {
  import std.file : exists;
  import std.process : environment;

  foreach (file; [
      environment.get("SSL_CERT_FILE", ""), "/etc/ssl/certs/ca-certificates.crt", "/etc/pki/tls/certs/ca-bundle.crt",
      "/etc/ssl/ca-bundle.pem", "/etc/ssl/cert.pem"
    ])
    if (file.length && exists(file))
      return file;
  return "";
}

/// The message of the service for a refused request.
string errorText(const RestException e) {
  auto j = e.jsonResult;
  if (j.type == Json.Type.object && "error" in j && j["error"].type == Json.Type.object && "message" in j["error"]
    && j["error"]["message"].type == Json.Type.string)
    return j["error"]["message"].get!string;
  return e.msg;
}

class TranslationClient {
  ITranslationApi api; /// the resources of the tenant
  IAuthApi auth;
  protected string root; /// without a slash at the end
  protected ClientOptions options;
  protected HTTPClientSettings http;

  this(string url, ClientOptions options = ClientOptions.init) {
    auto u = URL(url.stripRight("/"));
    enforce(u.schema == "http" || u.schema == "https", "the address must start with http:// or https://, not '" ~ url ~ "'");
    root = u.toString.stripRight("/");
    this.options = options;
    http = new HTTPClientSettings;
    http.connectTimeout = options.timeout;
    http.readTimeout = options.timeout;
    if (u.schema == "https") {
      import std.file : exists;

      auto authorities = options.caFile.length ? options.caFile : systemAuthorities;
      enforce(authorities.length, "found no certificate authorities of the system: name a PEM file with them");
      enforce(exists(authorities), "there is no file '" ~ authorities ~ "'");
      http.tlsContextSetup = (TLSContext context) @safe nothrow {
        try {
          context.peerValidationMode = TLSPeerValidationMode.trustedCert; // also compares the host name
          context.useTrustedCertificateFile(authorities);
        } catch (Exception) { // unreadable: nothing is trusted, the connection fails
        }
      };
    }
    api = implement!ITranslationApi(options.restPath);
    auth = implement!IAuthApi("/auth");
  }

  protected I implement(I)(string path) {
    auto settings = new RestInterfaceSettings;
    settings.baseURL = URL(root ~ path ~ "/");
    settings.httpClientSettings = http;
    auto client = new RestInterfaceClient!I(settings);
    client.requestFilter = (HTTPClientRequest req) @safe { addHeaders(req); };
    return client;
  }

  protected void addHeaders(scope HTTPClientRequest req) {
    if (options.token.length)
      req.headers["Authorization"] = "Bearer " ~ options.token;
    if (options.tenant.length)
      req.headers["X-Tenant-Id"] = options.tenant; // decides only without a login (authMode open)
    if (options.language.length)
      req.headers["Accept-Language"] = options.language;
  }

  string token() const {
    return options.token;
  }

  /// Use the token of the answer from now on.
  LoginAnswer login(string user, string password) {
    options.token = "";
    auto answer = auth.login(Credentials(user, password, options.tenant));
    options.token = answer.access_token;
    return answer;
  }

  /// Service and storage. Never throws for a service that answers "DOWN".
  HealthAnswer health(string check = "") {
    int status;
    auto text = transfer(HTTPMethod.GET, root ~ "/health" ~ (check.length ? "/" ~ check : ""), "", "", status);
    return HealthAnswer.fromJson(parsed(text, status));
  }

  /// resource "": all (not as CSV).
  string exportData(string resource = "", DataFormat format = DataFormat.json) {
    return sent(HTTPMethod.GET, "/export?resource=" ~ encoded(resource) ~ "&format=" ~ cast(string) format);
  }

  ImportReport importData(string data, DataFormat format = DataFormat.json, string resource = "", bool overwrite = false) {
    return ImportReport.fromJson(parseJsonString(sent(HTTPMethod.POST, "/import?resource=" ~ encoded(resource) ~ "&format="
        ~ cast(string) format ~ "&overwrite=" ~ overwrite.to!string, data, format == DataFormat.csv ? "text/csv"
        : format == DataFormat.yaml ? "application/yaml" : "application/json")));
  }

  /// wholeService: all tenants, for administrators of the provider.
  string backup(bool wholeService = false) {
    return sent(HTTPMethod.GET, "/backup" ~ (wholeService ? "?scope=service" : ""));
  }

  RestoreReport restore(string data) {
    return RestoreReport.fromJson(parseJsonString(sent(HTTPMethod.POST, "/restore", data, "application/json")));
  }

  private static string encoded(string text) @trusted {
    import std.uri : encodeComponent;

    return encodeComponent(text);
  }

  /// Files are sent and answered as they are, without a JSON envelope.
  private string sent(HTTPMethod method, string path, string data = "", string type = "") {
    int status;
    auto text = transfer(method, root ~ options.restPath ~ path, data, type, status);
    if (status < 200 || status >= 300)
      throw new RestException(status, parsed(text, status));
    return text;
  }

  private static Json parsed(string text, int status) {
    try
      return parseJsonString(text);
    catch (Exception)
      throw new RestException(status, "The answer is not from a Translation Hub service");
  }

  private string transfer(HTTPMethod method, string url, string data, string type, out int status) {
    string text;
    int code;
    requestHTTP(url, (scope HTTPClientRequest req) {
      req.method = method;
      addHeaders(req);
      if (method == HTTPMethod.POST)
        req.writeBody(cast(const(ubyte)[]) data, type);
    }, (scope res) { code = res.statusCode; text = res.bodyReader.readAllUTF8(); }, http);
    status = code;
    return text;
  }
}

///
unittest {
  import std.exception : collectExceptionMsg;

  assert(collectExceptionMsg(new TranslationClient("ftp://x")).canFind("http://"));
  assert(collectExceptionMsg(new TranslationClient("https://localhost", ClientOptions(caFile: "/nonexistent.pem"))).canFind(
      "/nonexistent.pem"));
  assert(errorText(new RestException(400, parseJsonString(`{"error": {"code": "400", "message": "No"}}`))) == "No");
}
