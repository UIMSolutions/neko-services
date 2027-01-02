"""Local mutual TLS handshake using the actual exporter's SSLContext."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import socket
import ssl
import subprocess
import tempfile

from forward import configured_endpoint


def openssl(*args):
    subprocess.run(["openssl", *args], cwd=root, check=True, stderr=subprocess.PIPE)


def leaf(name, usage):
    directory = root / name
    directory.mkdir()
    (directory / "ca.pem").write_bytes((root / "ca.pem").read_bytes())
    extension = ("basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\n"
                 "authorityKeyIdentifier=keyid:always\nsubjectKeyIdentifier=hash\n"
                 "extendedKeyUsage=" + usage + "\n")
    if usage == "serverAuth":
        extension += "subjectAltName=IP:127.0.0.1\n"
    (directory / "extensions").write_text(extension)
    openssl("req", "-new", "-nodes", "-newkey", "rsa:2048", "-keyout", name + "/key.pem",
            "-subj", "/CN=" + name, "-out", "leaf.csr")
    openssl("x509", "-req", "-in", "leaf.csr", "-CA", "ca.pem", "-CAkey", "ca.key",
            "-CAcreateserial", "-days", "1", "-extfile", name + "/extensions",
            "-out", name + "/cert.pem")


def receive():
    conn, _ = listener.accept()
    with conn, server.wrap_socket(conn, server_side=True) as peer:
        return peer.getpeercert()["subject"][0][0][1]


def verify(endpoint, expected):
    future = pool.submit(receive)
    with socket.create_connection((endpoint.host, endpoint.port), timeout=5) as conn:
        context = endpoint.tls()
        context.verify_flags |= ssl.VERIFY_X509_STRICT
        with context.wrap_socket(conn, server_hostname=endpoint.host):
            assert future.result(timeout=5) == expected


with tempfile.TemporaryDirectory() as tmp, socket.socket() as listener, ThreadPoolExecutor(1) as pool:
    root = Path(tmp)
    openssl("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
            "-addext", "basicConstraints=critical,CA:TRUE,pathlen:0",
            "-addext", "keyUsage=critical,keyCertSign,cRLSign",
            "-addext", "subjectKeyIdentifier=hash",
            "-subj", "/CN=test-ca", "-keyout", "ca.key", "-out", "ca.pem")
    leaf("server", "serverAuth")
    leaf("worker1", "clientAuth")
    leaf("worker2", "clientAuth")
    server = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    server.load_cert_chain(root / "server/cert.pem", root / "server/key.pem")
    server.load_verify_locations(root / "ca.pem")
    server.verify_flags |= ssl.VERIFY_X509_STRICT
    server.verify_mode = ssl.CERT_REQUIRED
    listener.bind(("127.0.0.1", 0))
    listener.listen()
    listener.settimeout(5)
    active = root / "current"
    active.symlink_to("worker1")
    env = dict(BROKER_HOST="127.0.0.1", BROKER_PORT=listener.getsockname()[1],
               BROKER_IDENTITY_DIR=str(active))
    original = configured_endpoint(env)
    verify(original, "worker1")
    (root / "next").symlink_to("worker2")
    (root / "next").replace(active)
    verify(configured_endpoint(env), "worker2")
    assert original.cert.endswith("/worker1/cert.pem")
    (root / "worker2/key.pem").unlink()
    try:
        configured_endpoint(env)
    except ValueError:
        pass
    else:
        raise AssertionError("Incomplete identity accepted")
print("Local mTLS rotation passed")
