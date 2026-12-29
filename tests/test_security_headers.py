"""Every response carries the security headers, the policy matches what the pages load,
and the interactive API pages are off in production."""

import re
from pathlib import Path

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app import main
from app.security_headers import CONTENT_SECURITY_POLICY, SECURITY_HEADERS

client = TestClient(main.app)
STATIC_DIR = Path(main.__file__).parent / "static"


@pytest.mark.parametrize("path", ["/", "/book", "/health", "/static/app.js", "/no-such-page"])
def test_every_response_carries_the_security_headers(path):
    response = client.get(path)
    for name, value in SECURITY_HEADERS.items():
        assert response.headers[name] == value, f"{path} is missing {name}"


def test_error_responses_from_a_post_route_carry_them_too():
    response = client.post("/api/ask", json={})
    assert response.status_code == 422
    assert response.headers["x-frame-options"] == "DENY"


def test_the_policy_allows_no_inline_script_or_style():
    assert "unsafe-inline" not in CONTENT_SECURITY_POLICY
    assert "unsafe-eval" not in CONTENT_SECURITY_POLICY


@pytest.mark.parametrize("page", sorted(STATIC_DIR.glob("*.html")), ids=lambda page: page.name)
def test_pages_load_only_what_the_policy_allows(page):
    html = page.read_text()
    assert not re.search(r"<script(?![^>]*\bsrc=)", html), "inline scripts are blocked"
    assert not re.search(r"<style|\sstyle=|\son\w+=", html), (
        "inline styles and handlers are blocked"
    )
    # Stylesheets and scripts from another site must be named in the policy. A preconnect
    # link loads nothing by itself.
    loaded = re.findall(
        r'<(?:script|link rel="stylesheet")[^>]*(?:src|href)="(https://[^/"]+)', html
    )
    for origin in loaded:
        assert origin in CONTENT_SECURITY_POLICY, f"{page.name} loads from {origin}"


@pytest.mark.parametrize("path", ["/docs", "/redoc", "/openapi.json"])
def test_the_interactive_api_pages_are_off_in_production(path):
    production = TestClient(FastAPI(**main.docs_pages(is_production=True)))
    development = TestClient(FastAPI(**main.docs_pages(is_production=False)))
    assert production.get(path).status_code == 404
    assert development.get(path).status_code == 200
