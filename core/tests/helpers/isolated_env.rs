//! Give a single libtest case its own environment without modifying the
//! process shared by parallel tests. The child still runs the real test.
use std::{env, process::Command, thread};

/// Returns true in the parent after checking the child, false in the child.
pub fn ran_in_child(vars: &[(&str, &str)]) -> bool {
    const CASE: &str = "MONOLITH_FIXTURE_CASE";
    let thread = thread::current();
    let name = thread.name().expect("named libtest thread");
    if env::var(CASE).as_deref() == Ok(name) {
        for &(key, value) in vars {
            assert!(env::var(key).as_deref() == Ok(value), "missing {key}");
        }
        return false;
    }
    let output = Command::new(env::current_exe().unwrap())
        .args(["--exact", name, "--nocapture"])
        .env(CASE, name)
        .envs(vars.iter().copied())
        .output()
        .unwrap();
    let stdout = String::from_utf8_lossy(&output.stdout);
    assert!(
        output.status.success() && stdout.contains("1 passed"),
        "{name} child failed: {stdout}\n{}",
        String::from_utf8_lossy(&output.stderr)
    );
    true
}
