from fastapi.testclient import TestClient

from app import db
from app.main import app
from tests.conftest import ALL_KEYS

client = TestClient(app)


def test_health_ok_when_every_provider_is_configured(use_settings):
    use_settings(**ALL_KEYS)
    body = client.get("/health").json()
    assert body["status"] == "ok"
    assert all(body["providers"].values())
    assert body["embedding_model"] == "voyage-4-lite"


def test_health_degraded_and_specific_when_keys_are_missing(use_settings):
    use_settings(voyage_api_key="pa-test")
    body = client.get("/health").json()
    assert body["status"] == "degraded"
    assert body["providers"] == {
        "supabase": False,
        "anthropic": False,
        "typesafe": False,
        "voyage": True,
    }


def test_health_never_leaks_key_values(use_settings):
    use_settings(**ALL_KEYS)
    text = client.get("/health").text
    for value in ALL_KEYS.values():
        if value.startswith("https://"):
            continue
        assert value not in text


def test_root_serves_the_demo_page_with_the_fictional_notice(use_settings):
    use_settings()
    page = client.get("/")
    assert page.headers["content-type"].startswith("text/html")
    assert "Family Clinic Assistant" in page.text
    assert "Not medical advice" in page.text


def test_ready_ok_when_the_database_answers(monkeypatch):
    async def answers():
        return None

    monkeypatch.setattr(db, "ping", answers)
    response = client.get("/health/ready")
    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "ok" and body["database"] is True
    assert isinstance(body["latency_ms"], int)
    assert response.headers["cache-control"] == "no-store"


def test_ready_is_503_when_the_database_does_not_answer(monkeypatch):
    async def paused():
        raise RuntimeError("project ref abc123 is paused")

    monkeypatch.setattr(db, "ping", paused)
    response = client.get("/health/ready")
    assert response.status_code == 503
    assert response.json() == {"status": "down", "database": False}
    assert "abc123" not in response.text
    assert response.headers["cache-control"] == "no-store"
