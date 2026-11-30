#!/usr/bin/env python3
"""Run the ordinary isolated parity drivers with a shared history/service fixture."""
import importlib.util
import json
import sys
from pathlib import Path


SCRIPTS = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(SCRIPTS))
import parity_data


def history_fixture(now, rev=parity_data.REV_BASE, group=None):
    data = original_bundle(now, rev, group)
    data['events'].append(dict(event='service-status', payload=dict(
        rev=rev + 20, service='notifications', available=not unavailable,
        detail='Fixture notification service is unavailable' if unavailable else 'available', connects=1)))
    return data


if __name__ == '__main__':
    engine, plan, *args = sys.argv[1:]
    assert engine in ('tauri', 'qml'), engine
    unavailable = bool(json.loads(Path(plan).read_text()).get('notificationUnavailable'))
    original_bundle = parity_data.bundle
    parity_data.bundle = history_fixture
    spec = importlib.util.spec_from_file_location('parity_history', SCRIPTS / f'parity-{engine}.py')
    assert spec and spec.loader
    driver = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(driver)
    sys.argv = [sys.argv[0], '--plan', plan, *args]
    sys.exit(driver.main())
