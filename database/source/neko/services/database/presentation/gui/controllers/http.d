/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Kleiner HTTP/1.1-Server nur für die Oberfläche des Admin-Clients: lauscht auf 127.0.0.1, eine Verbindung pro
/// Anfrage (Connection: close). Jede Verbindung liest in einem eigenen Thread, die Anfragen selbst laufen
/// nacheinander unter einer Sperre, damit der REST-Client nicht von zwei Threads gleichzeitig benutzt wird.
module neko.services.database.presentation.gui.controllers.http;

import core.sync.mutex : Mutex;
import core.thread : Thread;
import core.time : seconds;
import std.algorithm : findSplit, startsWith;
import std.array : split;
import std.conv : to;
import std.socket;
import std.string : indexOf, strip, toLower;
import std.uri : decodeComponent;

/// Eine eingegangene Anfrage. Kopfzeilen mit kleingeschriebenen Namen.
struct Request {
    string method, path, rawQuery;
    string[string] headers;
    string[][string] query, form;
    string body;

    /// Wert aus dem Formular, sonst aus der Abfrage; leer, wenn er fehlt.
    string opIndex(string name) const {
        if (auto v = name in form)
            return (*v).length ? (*v)[0] : "";
        if (auto v = name in query)
            return (*v).length ? (*v)[0] : "";
        return "";
    }

    /// Alle Werte eines Formularfelds (Kontrollkästchen mit gleichem Namen).
    const(string)[] all(string name) const {
        if (auto v = name in form)
            return *v;
        return null;
    }

    /// Kontrollkästchen: gesendet heißt angehakt.
    bool checked(string name) const {
        return (name in form) !is null;
    }

    string header(string name) const {
        return headers.get(name.toLower, "");
    }

    string cookie(string name) const {
        foreach (part; header("cookie").split(";"))
            if (auto kv = part.strip.findSplit("="))
                if (kv[0] == name)
                    return kv[2];
        return "";
    }

    /// Von htmx gesendet (nicht die erste Navigation des Fensters).
    bool htmx() const {
        return header("hx-request") == "true";
    }

    /// Pfadsegmente, dekodiert: /users/a%2Fb/edit ergibt ["users", "a/b", "edit"].
    string[] segments() const {
        string[] result;
        foreach (s; path.split("/"))
            if (s.length)
                result ~= decode(s);
        return result;
    }
}

struct Response {
    int status = 200;
    string body;
    string contentType = "text/html; charset=utf-8";
    string[string] headers;

    static Response html(string body, int status = 200) {
        return Response(status, body);
    }

    /// Weiterleitung nach POST (post/redirect/get); htmx folgt ihr und tauscht die neue Seite ein.
    static Response redirect(string location) {
        Response r;
        r.status = 303;
        r.headers["Location"] = location;
        return r;
    }

    static Response text(string body, int status, string contentType = "text/plain; charset=utf-8") {
        return Response(status, body, contentType);
    }
}

alias Handler = Response delegate(ref Request);

/// Startet den Server auf einem freien Port von 127.0.0.1 in einem Hintergrund-Thread und gibt den Port zurück.
/// Der Thread läuft, bis das Programm endet.
ushort serveLoopback(Handler handler, ushort port = 0) {
    auto listener = new TcpSocket(AddressFamily.INET);
    listener.setOption(SocketOptionLevel.SOCKET, SocketOption.REUSEADDR, true);
    listener.bind(new InternetAddress("127.0.0.1", port));
    listener.listen(32);
    immutable bound = (cast(InternetAddress) listener.localAddress).port;
    auto lock = new Mutex;
    auto acceptor = new Thread({
        while (true) {
            Socket connection;
            try
                connection = listener.accept();
            catch (Exception)
                continue;
            startWorker(connection, handler, lock);
        }
    });
    acceptor.isDaemon = true;
    acceptor.start();
    return bound;
}

/// Eigene Funktion, damit jeder Thread seinen eigenen Rahmen hat: ein Delegate in der Schleife sähe die Variable der
/// nächsten Runde.
private void startWorker(Socket connection, Handler handler, Mutex lock) {
    auto worker = new Thread({ serveConnection(connection, handler, lock); });
    worker.isDaemon = true;
    worker.start();
}

private enum maxHeader = 64 * 1024;
private enum maxBody = 16 * 1024 * 1024;

private void serveConnection(Socket connection, Handler handler, Mutex lock) {
    scope (exit) {
        connection.shutdown(SocketShutdown.BOTH);
        connection.close();
    }
    connection.setOption(SocketOptionLevel.SOCKET, SocketOption.RCVTIMEO, 15.seconds);
    Response response;
    try {
        auto request = receive(connection);
        lock.lock();
        scope (exit)
            lock.unlock();
        try
            response = handler(request);
        catch (Exception e)
            response = Response.text("Internal error: " ~ e.msg, 500);
    } catch (BadRequest e)
        response = Response.text(e.msg, e.status);
    catch (Exception)
        return; // Verbindung abgebrochen oder Zeit abgelaufen: niemand wartet auf eine Antwort
    send(connection, response);
}

private class BadRequest : Exception {
    int status;

    this(int status, string msg) {
        super(msg);
        this.status = status;
    }
}

private Request receive(Socket connection) {
    char[] buffer;
    char[8192] chunk;
    ptrdiff_t headerEnd = -1;
    while (headerEnd < 0) {
        auto n = connection.receive(chunk[]);
        if (n <= 0)
            throw new Exception("closed");
        buffer ~= chunk[0 .. n];
        headerEnd = (cast(string) buffer).indexOf("\r\n\r\n");
        if (headerEnd < 0 && buffer.length > maxHeader)
            throw new BadRequest(431, "Request header too large");
    }
    auto request = parseHead(cast(string) buffer[0 .. headerEnd].idup);
    size_t length;
    if (auto v = "content-length" in request.headers) {
        try
            length = (*v).strip.to!size_t;
        catch (Exception)
            throw new BadRequest(400, "Invalid Content-Length");
    }
    if (length > maxBody)
        throw new BadRequest(413, "Request too large");
    auto rest = buffer[headerEnd + 4 .. $];
    while (rest.length < length) {
        auto n = connection.receive(chunk[]);
        if (n <= 0)
            throw new Exception("closed");
        rest ~= chunk[0 .. n];
    }
    request.body = cast(string) rest[0 .. length].idup;
    if (request.header("content-type").startsWith("application/x-www-form-urlencoded"))
        request.form = parseQuery(request.body);
    return request;
}

/// Anfragezeile und Kopfzeilen.
Request parseHead(string head) {
    auto lines = head.split("\r\n");
    if (lines.length == 0)
        throw new BadRequest(400, "Empty request");
    auto first = lines[0].split(" ");
    if (first.length != 3 || !first[2].startsWith("HTTP/1."))
        throw new BadRequest(400, "Invalid request line");
    Request r;
    r.method = first[0];
    auto target = first[1];
    if (!target.startsWith("/"))
        throw new BadRequest(400, "Invalid request target");
    if (auto q = target.findSplit("?")) {
        r.path = q[0];
        r.rawQuery = q[2];
    } else
        r.path = target;
    r.query = parseQuery(r.rawQuery);
    foreach (line; lines[1 .. $]) {
        auto kv = line.findSplit(":");
        if (kv[1].length)
            r.headers[kv[0].strip.toLower] = kv[2].strip;
    }
    return r;
}

/// application/x-www-form-urlencoded; ein Name kann mehrfach vorkommen.
string[][string] parseQuery(string text) {
    string[][string] result;
    foreach (pair; text.split("&")) {
        if (pair.length == 0)
            continue;
        auto kv = pair.findSplit("=");
        result[decode(kv[0])] ~= decode(kv[2]);
    }
    return result;
}

private string decode(string s) {
    import std.array : replace;

    try
        return decodeComponent(s.replace("+", " "));
    catch (Exception)
        throw new BadRequest(400, "Invalid URL encoding");
}

private void send(Socket connection, Response r) {
    import std.format : format;

    string head = format("HTTP/1.1 %s %s\r\nContent-Type: %s\r\nContent-Length: %s\r\nConnection: close\r\n"
            ~ "Cache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nReferrer-Policy: no-referrer\r\n",
            r.status, reason(r.status), r.contentType, r.body.length);
    foreach (name, value; r.headers)
        head ~= name ~ ": " ~ value ~ "\r\n";
    auto data = head ~ "\r\n" ~ r.body;
    while (data.length) {
        auto n = connection.send(data);
        if (n <= 0)
            return;
        data = data[n .. $];
    }
}

private string reason(int status) {
    switch (status) {
    case 200:
        return "OK";
    case 303:
        return "See Other";
    case 400:
        return "Bad Request";
    case 403:
        return "Forbidden";
    case 404:
        return "Not Found";
    case 405:
        return "Method Not Allowed";
    case 413:
        return "Payload Too Large";
    case 431:
        return "Request Header Fields Too Large";
    default:
        return status >= 500 ? "Internal Server Error" : "Status";
    }
}

unittest {
    auto r = parseHead("POST /users/a%2Fb/edit?x=1&x=2&y=a+b HTTP/1.1\r\nHost: 127.0.0.1:5000\r\nHX-Request: true\r\n"
            ~ "Cookie: a=1; hdbkey=abc=; other=2");
    assert(r.method == "POST" && r.path == "/users/a%2Fb/edit" && r.segments == ["users", "a/b", "edit"]);
    assert(r.query["x"] == ["1", "2"] && r["y"] == "a b" && r["missing"] == "");
    assert(r.htmx && r.header("Host") == "127.0.0.1:5000" && r.cookie("hdbkey") == "abc=" && r.cookie("b") == "");
    r.form = parseQuery("role=&cat=auth&cat=logs&active=on&y=form");
    assert(r["y"] == "form" && r.checked("active") && !r.checked("off") && r.all("cat") == ["auth", "logs"]);
    import std.exception : assertThrown;

    assertThrown!BadRequest(parseHead("GET http://evil/ HTTP/1.1"));
    assertThrown!BadRequest(parseQuery("a=%zz"));
}
