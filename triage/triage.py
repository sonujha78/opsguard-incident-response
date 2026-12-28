import json
import socket
import time
from datetime import UTC, datetime
from http.client import HTTPConnection
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import urlencode
from urllib.request import urlopen

ALLOWED = {"api-blue", "api-green"}
COOLDOWN = 300
last_restart = {}


class DockerConnection(HTTPConnection):
    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(30)
        self.sock.connect("/var/run/docker.sock")


def get_json(url):
    try:
        with urlopen(url, timeout=5) as response:
            return json.load(response)["data"]["result"]
    except Exception as error:
        return f"unavailable: {error}"


def evidence(service):
    start = int((time.time() - 600) * 1e9)
    logs = urlencode({"query": f'{{service="{service}"}}', "limit": 30, "start": start})
    errors = urlencode({"query": 'sum(rate(http_requests_total{status=~"5.."}[5m]))'})
    return {
        "logs": get_json(f"http://loki:3100/loki/api/v1/query_range?{logs}"),
        "error_rate": get_json(f"http://prometheus:9090/api/v1/query?{errors}"),
    }


def remediate(alert, service):
    if alert != "APIDown" or service not in ALLOWED:
        return "none: needs a human"
    if time.time() - last_restart.get(service, 0) < COOLDOWN:
        return "none: restarted recently, needs a human"
    last_restart[service] = time.time()
    conn = DockerConnection("localhost")
    conn.request("POST", f"/containers/opsguard-incident-response-{service}-1/restart")
    status = conn.getresponse().status
    conn.close()
    return f"restarted {service}" if status == 204 else f"restart failed: HTTP {status}"


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        for item in body.get("alerts", []):
            if item.get("status") != "firing":
                continue
            labels = item["labels"]
            name = labels["alertname"]
            service = labels.get("instance", "").split(":")[0]
            report = {"time": datetime.now(UTC).isoformat(), "alert": name, "service": service,
                      "evidence": evidence(service if service in ALLOWED else "nginx")}
            try:
                report["action"] = remediate(name, service)
            except OSError as error:
                report["action"] = f"restart failed: {error}"
            with open(f"/incidents/{int(time.time() * 1000)}-{name}.json", "w") as file:
                json.dump(report, file, indent=2)
            print(name, service, report["action"], flush=True)
        self.send_response(200)
        self.end_headers()


HTTPServer(("0.0.0.0", 5000), Handler).serve_forever()
