#!/usr/bin/env python3
"""Build a real backend, run it on loopback, and verify offline assets byte-for-byte."""
import argparse
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import time
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
# environment prefix, executable, DUB configuration, asset path, login path
PROJECTS = {
    "database": ["","neko-database","application","/vendor","/admin/login"],
    "directory": ["IDENTITY_DIRECTORY","neko-directory-platform-service","defaultRun","/ui/assets","/ui/login"],
}
TYPES = {
    "tabler.min.css": {"text/css"},
    "tabler.min.js": {"application/javascript", "text/javascript"},
    "htmx.min.js": {"application/javascript", "text/javascript"},
    "tabler-icons.min.css": {"text/css"},
    "tabler-icons.woff2": {"font/woff2"},
    "LICENSE.tabler": {"text/plain"},
    "LICENSE.htmx": {"text/plain"},
    "LICENSE.tabler-icons": {"text/plain"},
}

class LocalRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if not newurl.startswith(ORIGIN + "/"):
            raise AssertionError(f"Redirect outside the application: {newurl}")
        return super().redirect_request(req, fp, code, msg, headers, newurl)

def available_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("project", choices=PROJECTS)
    parser.add_argument("--build", action="store_true", help="build with LDC before starting")
    args = parser.parse_args()
    prefix, binary, config, assets, login = PROJECTS[args.project]
    backend = ROOT / args.project / "backend"
    if args.build:
        subprocess.run(["dub", "build", "--compiler=ldc2", "--config=" + config],
                       cwd=backend, check=True)
    env = os.environ.copy()
    port = available_port()
    global ORIGIN
    ORIGIN = f"http://127.0.0.1:{port}"
    env.update({"PORT": str(port)})
    with tempfile.TemporaryDirectory(prefix="offline-web-") as temp:
        # Keep test-only storage out of the repository and production configuration.
        cwd = Path(temp)
        if args.project == "database":
            env.update({"HOST": "127.0.0.1", "HDB_MODE": "single",
                        "HDB_CONFIG": str(backend / "config" / "default.json"),
                        "PUBLIC_DIR": str(backend / "public"),
                        "ADMIN_PASSWORD": "offline-test-only-123"})
        else:
            env.update({"IDENTITY_DIRECTORY_HOST": "127.0.0.1",
                        "IDENTITY_DIRECTORY_PORT": str(port),
                        "IDENTITY_DIRECTORY_STORAGE": "memory",
                        "IDENTITY_DIRECTORY_CONFIG_FILE": str(backend / "config" / "default.json")})
        with tempfile.TemporaryFile(mode="w+b") as log:
            process = subprocess.Popen([str(backend / "build" / binary)], cwd=cwd,
                                       env=env, stdout=log, stderr=subprocess.STDOUT)
            try:
                for _ in range(60):
                    if process.poll() is not None:
                        raise RuntimeError(f"Server exited: {process.returncode}")
                    try:
                        with socket.create_connection(("127.0.0.1", port), timeout=0.5):
                            break
                    except OSError:
                        time.sleep(0.5)
                else:
                    raise RuntimeError("Server did not start")
                opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), LocalRedirect())
                for name, types in TYPES.items():
                    url = ORIGIN + assets + "/" + name
                    with opener.open(url, timeout=10) as response:
                        assert response.status == 200 and response.url == url, url
                        assert response.headers.get_content_type() in types, (url, response.headers)
                        expected = (backend / "public" / "vendor" / name).read_bytes()
                        assert response.read() == expected, f"Corrupt asset: {url}"
                with opener.open(ORIGIN + login, timeout=10) as response:
                    html = response.read().decode("utf-8")
                    assert assets + "/tabler.min.css" in html, response.url
                    assert not any(cdn in html for cdn in ("cdn.jsdelivr.net", "unpkg.com")), response.url
                if args.project == "database":
                    try:
                        opener.open(ORIGIN + "/vendor/not-a-published-asset", timeout=10)
                    except urllib.error.HTTPError as error:
                        assert error.code == 401, error.code
                    else:
                        raise AssertionError("Unlisted vendor path must require authentication")
                print(f"{args.project}: offline runtime assets verified")
            except Exception:
                log.seek(0)
                print(log.read().decode("utf-8", errors="replace"))
                raise
            finally:
                process.terminate()
                try:
                    process.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()

if __name__ == "__main__":
    main()
