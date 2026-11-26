import os
import shutil
import socket
from datetime import datetime, timezone

from flask import Flask, jsonify

app = Flask(__name__)


@app.route("/health")
def health():
    return jsonify(status="ok")


@app.route("/api/status")
def status():
    with open("/proc/uptime") as f:
        uptime_s = int(float(f.read().split()[0]))
    disk = shutil.disk_usage("/")
    return jsonify(
        service="status-api",
        host=socket.gethostname(),
        time_utc=datetime.now(timezone.utc).isoformat(timespec="seconds"),
        uptime_seconds=uptime_s,
        load_1min=os.getloadavg()[0],
        disk_used_percent=round(disk.used / disk.total * 100, 1),
    )
