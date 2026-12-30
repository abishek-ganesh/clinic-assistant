"""The pages where people type say what this is, and the token page says who gets the data."""

from pathlib import Path

import pytest

from app import main

STATIC_DIR = Path(main.__file__).parent / "static"
DEMO_NOTE = "AI teaching demo. Never enter real patient or personal health information."


@pytest.mark.parametrize("page", ["index.html", "book.html", "token.html"])
def test_page_says_it_is_an_ai_demo_and_to_keep_health_information_out(page):
    assert DEMO_NOTE in (STATIC_DIR / page).read_text()


@pytest.mark.parametrize(
    "company", ["Anthropic", "TypeSafe", "Voyage AI", "Resend", "Supabase", "Vercel"]
)
def test_token_page_names_every_company_that_handles_data(company):
    notice = (STATIC_DIR / "token.html").read_text().split('class="data-notice"')[1]
    assert company in notice.split("</section>")[0]
