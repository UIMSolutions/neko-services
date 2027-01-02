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
    env["BUS_RETAIN_ACKED"] = "0"
    env.pop("BUS_POSTGRES_URL", None)
    env["BUS_STORAGE"] = "sqlite"
    if env.get("HDB_TEST_POSTGRES_URL"):
        del env["BUS_DB"]
        env["BUS_STORAGE"] = "postgres"
        env["BUS_POSTGRES_URL"] = env["HDB_TEST_POSTGRES_URL"]
    for phase in range(3):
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
            for endpoint in ["/live", "/ready"]:
                with urlopen(base + endpoint) as res:
                    assert res.status == 200
            try:
                urlopen(base + "/metrics")
                raise AssertionError("Anonymous metrics")
            except HTTPError as exc:
                assert exc.code == 401
            admin = {"Authorization": "Bearer " + keys["ADMIN"]}
            with urlopen(Request(base + "/metrics", headers=admin)) as res:
                values = res.read().decode()
                assert "neko_event_quarantined_groups " + str(int(phase == 1)) in values
                assert "private-value" not in values
            if phase == 0:
                api("", "subscribe", 401)
                api("CONSUMER", "subscribe", 403)
                api("ADMIN", "subscribe")
                for _ in range(2):
                    assert api("PRODUCER", "publish", id="42", payload="private-value")["offset"] == 0
                api("PRODUCER", "publish", 400, id="42", payload="changed")
                for attempt in range(3):
                    api("CONSUMER", "settle", offset=0, attempt=attempt, accepted=False)
            elif phase == 1:
                assert api("CONSUMER", "peek")["dead"]
                if os.environ.get("BROWSER_TEST"):
                    browser()
                else:
                    api("ADMIN", "retry", offset=0)
                api("CONSUMER", "settle", 400, offset=0, attempt=2, accepted=True)
                api("CONSUMER", "settle", offset=0, attempt=3, accepted=True)
                assert api("CONSUMER", "peek") == {}
            else:
                with urlopen(Request(base + "/v1/status", headers=admin)) as res:
                    row = json.load(res)[0]
                    assert row["first"] == row["next"] == 1 and row["lag"] == 0
                assert api("PRODUCER", "publish", id="42", payload="private-value")["offset"] == 0
                api("PRODUCER", "publish", 400, id="42", payload="changed")
                assert api("CONSUMER", "peek") == {}
                assert api("PRODUCER", "publish", id="43", payload="next")["offset"] == 1
        finally:
            process.terminate()
            process.wait(timeout=10)
print("Event bus restart and HTTP checks passed")
