
from flask import Flask, jsonify
import os

app = Flask(__name__)

PORT = int(os.environ.get("PORT", 8000))


@app.route("/")
def index():
    return " Hello! The server is running."


@app.route("/health")
def health():
    return jsonify(status="ok", port=PORT)


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=PORT)
