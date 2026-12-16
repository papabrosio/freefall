"""doctor on Linux (Kubuntu/KDE primary): session and portal rows, no macOS
permission panes, and a Linux-shaped fix when no model is reachable."""

from freefall import cli
from freefall.cli import doctor_fixes
from freefall.config import Config


def test_linux_perm_checks_kde_wayland(monkeypatch, tmp_path):
    monkeypatch.setenv("XDG_SESSION_TYPE", "wayland")
    monkeypatch.setenv("XDG_CURRENT_DESKTOP", "KDE")
    monkeypatch.setenv("XDG_RUNTIME_DIR", str(tmp_path))
    (tmp_path / "pipewire-0").touch()
    rows = cli._perm_checks_linux()
    text = " ".join(" ".join(row) for row in rows)
    assert "wayland" in text
    assert "xdg-desktop-portal-kde" in text
    assert "Super+Esc" in text
    assert "PipeWire" in text and "ok" in text
    # No macOS pane names: doctor_fixes must not invent System Settings fixes.
    assert not any(name in cli.PERM_PANES and status != "ok" for name, status, _ in rows)


def test_linux_perm_checks_x11(monkeypatch):
    monkeypatch.setenv("XDG_SESSION_TYPE", "x11")
    monkeypatch.setenv("XDG_CURRENT_DESKTOP", "KDE")
    monkeypatch.delenv("XDG_RUNTIME_DIR", raising=False)
    rows = cli._perm_checks_linux()
    text = " ".join(" ".join(row) for row in rows)
    assert "Esc twice" in text
    assert "portal picker" not in text


def test_doctor_fixes_linux_no_model(monkeypatch):
    monkeypatch.setattr(cli.sys, "platform", "linux")
    fixes = doctor_fixes([], set(), set(), Config())
    assert len(fixes) == 1
    assert "freefall demo" in fixes[0]
    assert "OPENROUTER_API_KEY" in fixes[0]
    assert "Freefall.app" not in fixes[0]
    assert "System Settings" not in fixes[0]


def test_local_servers_survives_invalid_proxy_env(monkeypatch):
    """A bracketed IPv6 NO_PROXY entry makes httpx raise on client creation;
    doctor's local-server check must report, not crash."""
    import asyncio

    monkeypatch.setenv("NO_PROXY", "localhost,[::1]")
    monkeypatch.setenv("no_proxy", "localhost,[::1]")
    rows = asyncio.run(cli._local_servers(Config()))
    assert [vendor for vendor, _ in rows] == ["ollama", "lmstudio", "vllm"]
