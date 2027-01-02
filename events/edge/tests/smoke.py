"""Integration test against a private, disposable SQLite database."""
import json, os, secrets, socket, subprocess, tempfile, time
from urllib.request import Request, urlopen
from urllib.error import HTTPError

keys = {name: secrets.token_hex(24) for name in ("ADMIN", "PRODUCER", "CONSUMER")}
with socket.socket() as sock:
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
base = f"http://127.0.0.1:{port}"

def api(role, path, status=200, **values):
    data = json.dumps(dict(topic="stock/update", group="north", **values)).encode()
    req = Request(base + "/v1/" + path, data=data,
                  headers={"Authorization": "Bearer " + keys.get(role, "invalid"),
                           "Content-Type": "application/json"})
    try:
        with urlopen(req, timeout=5) as response:
            assert response.status == status
            return json.load(response)
    except HTTPError as exc:
        assert exc.code == status, (path, exc.code, status)

def browser():
    from playwright.sync_api import sync_playwright
    with sync_playwright() as pw:
        chrome = pw.chromium.launch(executable_path=os.environ.get("CHROMIUM"))
        page = chrome.new_page()
        page.route("**/*", lambda route: route.continue_() if route.request.url.startswith(base + "/")
                   else route.abort())
        page.on("pageerror", lambda error: print("Browser error", error))
        page.on("response", lambda r: print("Browser response", r.status, r.url.split("?")[0]))
        page.goto(base)
        page.fill("#token", keys["ADMIN"])
        page.get_by_role("button", name="Gruppen laden", exact=True).click()
        page.get_by_role("button", name="Erneut freigeben", exact=True).click(timeout=5000)
        page.get_by_text("Aktiv").wait_for(timeout=5000)
        assert not page.locator("#groups").inner_text().count("private-value")
        chrome.close()

with tempfile.TemporaryDirectory() as tmp:
    env = dict(os.environ, BUS_PORT=str(port), BUS_DB=tmp + "/events.db",
               BUS_TENANT="tenant1", BUS_DOMAIN="local",
               **{"BUS_" + k: v for k, v in keys.items()})
    for phase in range(2):
        process = subprocess.Popen(["./server/neko-event-bus"], env=env)
        try:
            for _ in range(100):
                try:
                    with urlopen(base + "/", timeout=2) as res:
                        assert b"Gruppen laden" in res.read()
                    break
                except OSError:
                    time.sleep(.05)
            else:
                raise RuntimeError("Server unavailable")
            for asset, mime in [("tabler.css", "text/css"), ("htmx.js", "javascript")]:
                with urlopen(base + "/" + asset) as res:
                    assert mime in res.headers["Content-Type"] and len(res.read()) > 10000
            if phase == 0:
                api("", "subscribe", 401)
                api("CONSUMER", "subscribe", 403)
                api("ADMIN", "subscribe")
                for _ in range(2):
                    assert api("PRODUCER", "publish", id="42", payload="private-value")["offset"] == 0
                api("PRODUCER", "publish", 400, id="42", payload="changed")
                for attempt in range(3):
                    api("CONSUMER", "settle", offset=0, attempt=attempt, accepted=False)
            else:
                assert api("CONSUMER", "peek")["dead"]
                if os.environ.get("BROWSER_TEST"):
                    browser()
                else:
                    api("ADMIN", "retry", offset=0)
                api("CONSUMER", "settle", 400, offset=0, attempt=2, accepted=True)
                api("CONSUMER", "settle", offset=0, attempt=3, accepted=True)
                assert api("CONSUMER", "peek") == {}
        finally:
            process.terminate()
            process.wait(timeout=10)
print("Event bus restart and HTTP checks passed")
