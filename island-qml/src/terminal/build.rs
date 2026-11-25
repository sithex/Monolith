use std::{env, fs, io, path::Path, process::Command};

pub fn build(manifest: &Path, out: &Path) -> io::Result<()> {
    for path in ["src/terminal", "third_party/qmltermwidget"] {
        println!("cargo:rerun-if-changed={path}");
    }
    for name in ["QMAKE", "CARGO_TARGET_DIR", "CXX_QT_EXPORT_DIR"] {
        println!("cargo:rerun-if-env-changed={name}");
    }
    let build = out.join("terminal");
    fs::create_dir_all(&build)?;
    let export = env::var_os("CXX_QT_EXPORT_DIR").map(std::path::PathBuf::from);
    let target = env::var_os("CARGO_TARGET_DIR")
        .map(std::path::PathBuf::from)
        .or_else(|| {
            out.ancestors()
                .find(|p| p.join(".rustc_info.json").exists() || p.join("CACHEDIR.TAG").exists())
                .map(Path::to_path_buf)
        })
        .unwrap_or_else(|| manifest.join("target"));
    let module = export
        .unwrap_or_else(|| target.join("cxxqt"))
        .join("qml_modules/Monolith/Terminal");
    fs::create_dir_all(&module)?;
    for file in ["qmldir", "terminal.qmltypes"] {
        fs::copy(manifest.join("src/terminal").join(file), module.join(file))?;
    }
    let qmake = env::var_os("QMAKE").unwrap_or_else(|| "qmake6".into());
    run(Command::new(qmake)
        .current_dir(&build)
        .arg(manifest.join("src/terminal/renderer.pro")))?;
    let mut make = Command::new("make");
    make.current_dir(&build);
    if let Some(flags) = env::var_os("CARGO_MAKEFLAGS") {
        make.env("MAKEFLAGS", flags);
    }
    run(&mut make)?;
    println!("cargo:rustc-link-search=native={}", build.display());
    println!("cargo:rustc-link-lib=static=monolith_terminal");
    Ok(())
}

fn run(command: &mut Command) -> io::Result<()> {
    let status = command.status()?;
    if status.success() {
        Ok(())
    } else {
        Err(io::Error::other(format!("{command:?} failed: {status}")))
    }
}
