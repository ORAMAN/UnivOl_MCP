from __future__ import annotations

import socket

import pytest

from web_search_mcp.server import (
    PAGE_ASSIST_CHROME_ORIGIN,
    _bounded_int,
    _check_public_url,
    _normalise_results,
    _transport_security_settings,
    _validate_site,
)


def test_bounded_int_clamps_to_range() -> None:
    assert _bounded_int(0, minimum=1, maximum=10, name="limit") == 1
    assert _bounded_int(50, minimum=1, maximum=10, name="limit") == 10
    assert _bounded_int("4", minimum=1, maximum=10, name="limit") == 4


def test_bounded_int_rejects_non_integer() -> None:
    with pytest.raises(ValueError, match="expected an integer"):
        _bounded_int("abc", minimum=1, maximum=10, name="limit")


def test_site_validation() -> None:
    assert _validate_site("GitHub.COM") == "github.com"
    with pytest.raises(ValueError, match="domain name"):
        _validate_site("https://github.com/path")
    with pytest.raises(ValueError, match="domain name"):
        _validate_site("localhost")


def test_url_rejects_non_http_schemes() -> None:
    with pytest.raises(ValueError, match="http:// and https://"):
        _check_public_url("file:///C:/Windows/win.ini")


@pytest.mark.parametrize(
    "url",
    [
        "http://localhost/",
        "http://127.0.0.1/",
        "http://10.0.0.1/",
        "http://192.168.1.1/",
        "http://169.254.169.254/latest/meta-data/",
        "http://example.com:8080/",
        "http://user:password@example.com/",
    ],
)
def test_url_rejects_local_or_unsafe_targets(url: str) -> None:
    with pytest.raises(ValueError):
        _check_public_url(url)


def test_url_accepts_public_domain(monkeypatch: pytest.MonkeyPatch) -> None:
    fake_record = (socket.AF_INET, socket.SOCK_STREAM, 6, "", ("93.184.216.34", 443))
    monkeypatch.setattr(socket, "getaddrinfo", lambda *args, **kwargs: [fake_record])
    assert _check_public_url("https://example.com/article#section") == "https://example.com/article"


def test_url_rejects_domain_resolving_to_private_ip(monkeypatch: pytest.MonkeyPatch) -> None:
    fake_record = (socket.AF_INET, socket.SOCK_STREAM, 6, "", ("192.168.1.10", 80))
    monkeypatch.setattr(socket, "getaddrinfo", lambda *args, **kwargs: [fake_record])
    with pytest.raises(ValueError, match="Private or non-public IP"):
        _check_public_url("http://example.com/")


def test_search_results_are_normalised() -> None:
    rows = _normalise_results(
        [
            {"title": "Example", "href": "https://example.com", "body": "Snippet"},
            {"title": None, "url": "https://example.org", "body": None},
        ]
    )
    assert rows == [
        {"title": "Example", "url": "https://example.com", "snippet": "Snippet"},
        {"title": "", "url": "https://example.org", "snippet": ""},
    ]


def test_transport_security_allows_page_assist_origin_by_default() -> None:
    settings = _transport_security_settings()
    assert settings.enable_dns_rebinding_protection is True
    assert "127.0.0.1:*" in settings.allowed_hosts
    assert PAGE_ASSIST_CHROME_ORIGIN in settings.allowed_origins


def test_transport_security_allowlists_are_configurable(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setenv("MCP_ALLOWED_HOSTS", "127.0.0.1:*,192.168.1.180:*")
    monkeypatch.setenv(
        "MCP_ALLOWED_ORIGINS",
        "chrome-extension://customextensionid,http://localhost:8765",
    )
    settings = _transport_security_settings()
    assert settings.allowed_hosts == ["127.0.0.1:*", "192.168.1.180:*"]
    assert settings.allowed_origins == [
        "chrome-extension://customextensionid",
        "http://localhost:8765",
    ]
