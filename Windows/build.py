"""Build a portable Windows x64 ZIP on macOS, Linux or Windows.

From the project root, run npm ci --prefix Windows --ignore-scripts followed by
python3 Windows/build.py. Only the pinned Electron runtime is downloaded.
"""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
from urllib.request import urlopen
from zipfile import ZIP_DEFLATED, ZipFile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
CACHE = ROOT / ".build" / "runtime"
DIST = ROOT / "dist"
ELECTRON = "45.8.2"
RUNTIME = f"electron-v{ELECTRON}-win32-x64.zip"
SHA256 = "995589212d0daceb6e37e828dcc565765c343aba9bf2b7acbc4f912c8b1be3b3"
URL = f"https://github.com/electron/electron/releases/download/v{ELECTRON}/{RUNTIME}"
APP = "ZiChuang/resources/app/"
EXE = "ZiChuang/ZiChuang.exe"
SOURCES = {
    "Windows": ("main.cjs", "preload.cjs", "session.cjs", "controls.cjs", "history.cjs",
                "visibility.cjs", "index.html", "ui.js", "ui.css"),
    "Resources": ("Home.html", "Chapter.html", "Extract.js", "Reading.css",
                  "Lake.svg", "AppIcon.png", "AppIcon.ico"),
}


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def runtime():
    CACHE.mkdir(parents=True, exist_ok=True)
    cached = CACHE / RUNTIME
    if not cached.exists():
        with TemporaryDirectory(dir=CACHE) as directory:
            download = Path(directory) / RUNTIME
            with urlopen(URL, timeout=120) as response, download.open("wb") as output:
                shutil.copyfileobj(response, output)
            if sha256(download) != SHA256:
                raise ValueError("Unexpected SHA-256 for downloaded Electron runtime")
            download.replace(cached)
    elif sha256(cached) != SHA256:
        raise ValueError(f"Unexpected Electron checksum. Check the cached file at {cached}")
    return cached


def app_files():
    package = json.loads((HERE / "package.json").read_text(encoding="utf-8"))
    manifest = {key: package[key] for key in ("name", "productName", "version", "description")}
    manifest["main"] = "Windows/main.cjs"
    files = {APP + "package.json": json.dumps(manifest, ensure_ascii=False, indent=2).encode()}
    for folder, names in SOURCES.items():
        for name in names:
            path = ROOT / folder / name
            if path.is_symlink() or not path.is_file():
                raise ValueError(f"Missing or unexpected input: {path}")
            data = path.read_bytes()
            if name in ("Home.html", "Chapter.html"):
                html = data.decode("utf-8")
                html = html.replace("⇧ ⌘ R", "Ctrl+Shift+R").replace("⌘ ", "Ctrl+")
                data = html.replace("⌘", "Ctrl").replace("⇧", "Shift").encode()
            files[APP + folder + "/" + name] = data
    return files, manifest["version"]


def build():
    files, version = app_files()
    tag = version[:-2] if version.endswith(".0") else version
    output = DIST / f"ZiChuang-{tag}-Windows-x64.zip"
    DIST.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=DIST) as directory:
        stage = Path(directory)
        source, branded = stage / "electron.exe", stage / "ZiChuang.exe"
        archive = stage / output.name
        with ZipFile(runtime()) as base:
            if base.read("version").decode().strip() != ELECTRON:
                raise ValueError("Wrong Electron runtime version")
            with base.open("electron.exe") as binary, source.open("wb") as target:
                shutil.copyfileobj(binary, target)
            subprocess.run(["node", str(HERE / "brand.mjs"), str(source), str(branded)], check=True)
            retained = set(base.namelist()) - {"electron.exe", "resources/default_app.asar"}
            if not {"LICENSE", "LICENSES.chromium.html"} <= retained:
                raise ValueError("Missing Electron licenses")
            with ZipFile(archive, "w", compression=ZIP_DEFLATED, compresslevel=6) as package:
                with branded.open("rb") as binary, package.open(EXE, "w") as target:
                    shutil.copyfileobj(binary, target)
                for name in sorted(retained):
                    with base.open(name) as binary, package.open("ZiChuang/" + name, "w") as target:
                        shutil.copyfileobj(binary, target)
                for name, data in files.items():
                    with package.open(name, "w") as target:
                        target.write(data)

        with ZipFile(archive) as package:
            expected = {"ZiChuang/" + name for name in retained} | set(files) | {EXE}
            if len(package.namelist()) != len(expected) or set(package.namelist()) != expected:
                raise ValueError("Unexpected files in ZIP")
            if package.testzip() or any(package.read(name) != data for name, data in files.items()):
                raise ValueError("ZIP verification failed")
        archive.replace(output)
    print(f"{sha256(output)}  {output}")


if __name__ == "__main__":
    build()
