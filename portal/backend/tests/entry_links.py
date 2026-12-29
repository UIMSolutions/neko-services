"""Exercise a freshly built backend with isolated storage on loopback."""
from http.client import HTTPConnection
from pathlib import Path
import os
import secrets
import socket
import subprocess
import tempfile
import time

binary = Path(__file__).resolve().parents[1] / "build/neko-portal-service"
with socket.socket() as sock:
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]


def request(path):
    conn = HTTPConnection("127.0.0.1", port, timeout=5)
    try:
        conn.request("GET", path)
        response = conn.getresponse()
        return response.status, response.getheader("Location"), response.read()
    finally:
        conn.close()


with tempfile.TemporaryDirectory() as work:
    env = dict(PATH=os.environ["PATH"], PORTAL_HOST="127.0.0.1", PORTAL_PORT=str(port),
               PORTAL_STORAGE="memory", PORTAL_ADMIN_PASSWORD=secrets.token_urlsafe(24))
    server = subprocess.Popen([binary], cwd=work, env=env, stdout=subprocess.DEVNULL)
    try:
        for _ in range(150):
            if server.poll() is not None:
                raise RuntimeError("Backend exited during startup")
            try:
                status, location, body = request("/")
                break
            except ConnectionRefusedError:
                time.sleep(.1)
        else:
            raise TimeoutError("Backend did not start")
        assert status in (302, 303) and location.split("?")[0] == "/login"
        for suffix in ("", "/"):
            result = request("/apps/portals" + suffix + "?next=/other")
            assert result[:2] == (302, "/"), result[:2]
        assert request("/apps/portals/extra")[0] == 404
    finally:
        server.terminate()
        server.wait(timeout=10)
print("portals entry checks passed")
