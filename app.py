"""hello-server: a minimal Flask web server for the DevOps course."""
import os
import socket

from flask import Flask, jsonify

app = Flask(__name__)

# Port and version come from environment variables
# (set in the Dockerfile / Helm chart), with safe defaults
PORT = int(os.environ.get("PORT", 5001))
APP_VERSION = os.environ.get("APP_VERSION", "dev")


@app.route("/")
def index():
    # hostname = pod name in Kubernetes, shows which pod answered
    return (
        f"Hello! The server is running.\n"
        f"Pod: {socket.gethostname()}\n"
        f"Version: {APP_VERSION}\n"
    )


@app.route("/health")
def health():
    return jsonify(status="ok", port=PORT, version=APP_VERSION)


if __name__ == "__main__":
    # 0.0.0.0 is required inside a container to accept outside traffic
    app.run(host="0.0.0.0", port=PORT)  # nosec B104
