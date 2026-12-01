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
    if engine == 'tauri' and any(s['id'] == 'history_gear' for s in json.loads(Path(plan).read_text())['states']):
        class GearRunner(driver.Runner):
            def state_history_gear(self, state):
                self.open_view('notifications')
                selector = '.notifications-view button[aria-label="Notification settings"]'
                js = '''new Promise((resolve, reject) => {
                  const deadline = performance.now() + 2500;
                  let clickedAt = null;
                  function frame(now) {
                    const gear = document.querySelector(SELECTOR);
                    if (gear && clickedAt === null) { clickedAt = now; gear.click(); }
                    const row = document.querySelector('.settings-panel [data-setting-id="notificationsEnabled"]');
                    if (clickedAt !== null && row?.contains(document.activeElement) && row.dataset.settingHighlight === 'true') {
                      resolve({row: row.dataset.settingId, afterMs: now - clickedAt});
                    } else if (now > deadline) { reject('notification gear did not focus its settings row'); }
                    else requestAnimationFrame(frame);
                  }
                  requestAnimationFrame(frame);
                })'''.replace('SELECTOR', json.dumps(selector))
                result = self.ev(js)
                assert result['row'] == 'notificationsEnabled', result
                self.meta[state['id']] = result

        setattr(driver, 'Runner', GearRunner)
    sys.argv = [sys.argv[0], '--plan', plan, *args]
    sys.exit(driver.main())
