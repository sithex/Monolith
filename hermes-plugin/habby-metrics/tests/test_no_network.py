"""Monolith's cache-only adaptation with temporary files and a fake Hermes cache."""
from datetime import datetime, timezone
import json
from pathlib import Path
import runpy
import sys
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from unittest.mock import patch


def plugin():
    # Loading the hook definitions is lazy: it neither installs nor starts the plugin.
    return runpy.run_path(str(Path(__file__).resolve().parent.parent / "__init__.py"))


def test_default_fetch_cannot_contact_provider():
    mod = plugin()
    try:
        mod["_default_fetch"]("https://example.invalid", "not-a-credential")
    except RuntimeError as error:
        assert "network fetching is disabled" in str(error)
    else:
        raise AssertionError("default fetch must reject all requests")


def test_hooks_force_cache_even_with_fetch_environment():
    mod = plugin()
    ensure = mod["_start"]
    # Functions retain runpy's execution globals, rather than its returned copy.
    state = ensure.__globals__
    modes = []
    threads = []
    state["Metrics"] = lambda out: SimpleNamespace(out=out, base_urls_snapshot={})
    state["_out_dir"] = lambda: Path("unused-metrics-test-home")
    state["PlanPoller"] = lambda out, urls, *, mode="cache", provider: modes.append((mode, provider)) or object()
    fake_thread = lambda **kwargs: SimpleNamespace(start=lambda: threads.append(kwargs["name"]))
    with patch.dict("os.environ", {"HABBY_METRICS_PLAN": "fetch"}), \
            patch.object(state["threading"], "Thread", fake_thread), \
            patch.object(state["atexit"], "register", lambda callback: None):
        ensure()
    assert modes == [("cache", "anthropic"), ("cache", "openai-codex")]
    assert threads == ["habby-metrics-writer", "habby-metrics-plan"]
    assert state["_started"] and not state["_disabled"]


def test_plan_mirrors_provider_cache_without_credentials_or_inverting_usage():
    mod = plugin()
    t = 1_800_000_000
    providers = ("anthropic", "openai-codex")
    snapshots = {
        provider: SimpleNamespace(
            provider=provider, fetched_at=datetime.fromtimestamp(t - 60, timezone.utc),
            windows=[SimpleNamespace(label=label, used_percent=used, reset_at=None)
                     for label, used in (("Session", pct), ("Weekly", None))],
            details=(), unavailable_reason=None, identity="account-private", raw={"token": "credential-private"},
        )
        for provider, pct in zip(providers, (100, 0))
    }
    cache = SimpleNamespace(
        cached_account_usage=lambda provider, base_url: snapshots.get(provider),
        snapshot_is_stale=lambda snapshot: False,
    )
    with TemporaryDirectory() as out, patch.dict(sys.modules, {
        "agent": SimpleNamespace(account_usage_cache=cache), "agent.account_usage_cache": cache,
    }):
        pollers = [mod["PlanPoller"](Path(out), lambda: (), provider=p, clock=lambda: t) for p in providers]
        codex = pollers[1]
        # Even a cache result with the wrong provider must stay absent.
        original = snapshots["openai-codex"]
        snapshots["openai-codex"] = snapshots["anthropic"]
        codex.tick()
        assert not codex.path.exists()
        snapshots["openai-codex"] = original
        for poller, provider, pct in zip(pollers, providers, (100, 0)):
            poller.tick()
            body = poller.path.read_text(encoding="utf-8")
            assert "account-private" not in body and "credential-private" not in body
            saved = json.loads(body)
            assert saved["provider"] == provider
            assert [w["used_percent"] for w in saved["windows"]] == [pct, None]
        assert pollers[0].path != codex.path


if __name__ == "__main__":
    test_default_fetch_cannot_contact_provider()
    test_hooks_force_cache_even_with_fetch_environment()
    test_plan_mirrors_provider_cache_without_credentials_or_inverting_usage()
    print("3 cache-only plugin tests passed (disposable fixtures, no Hermes runtime)")


def test_scratch_bootstrap_disables_dependency_installs():
    import os
    from _common import SCRATCH, isolate_env, rmtree, tmpdir

    scratch = tmpdir("isolated-")
    try:
        with patch.dict(os.environ):
            isolate_env(scratch)
            assert os.environ.get("HABBY_METRICS_SCRATCH") == str(SCRATCH)
            assert os.environ.get("HERMES_DISABLE_LAZY_INSTALLS") == "1"
    finally:
        rmtree(scratch)
