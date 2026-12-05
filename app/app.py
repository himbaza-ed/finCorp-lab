"""Minimal FinCorp service built by the artifact pipeline."""

from flask import Flask, jsonify

app = Flask(__name__)


@app.get("/")
def index():
    return jsonify(service="fincorp-app", status="running")


@app.get("/health")
def health():
    return jsonify(status="ok")
