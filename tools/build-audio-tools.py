"""Build the player's local-only Windows audio importer from pinned FFmpeg source.

Requires Python 3.12+, make, gpg, and an x86_64-w64-mingw32 GCC cross compiler.
No libraries are linked into Godot. The two standalone programs, matching source,
configuration and license travel together in the player distribution.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import urllib.request

ROOT = Path(__file__).resolve().parent.parent
LOCK = json.loads((ROOT / "tools/audio-tools.lock.json").read_text())
VERSION = LOCK["version"]
SOURCE_SHA256 = LOCK["sourceSha256"]
FINGERPRINT = LOCK["signingKeyFingerprint"]

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--work", type=Path, default=ROOT / ".local/audio-build")
parser.add_argument("--output", type=Path, default=ROOT / "artifacts/windows/audio-tools")
parser.add_argument("--cross-prefix", default="x86_64-w64-mingw32-")
parser.add_argument("--jobs", type=int, default=min(8, os.cpu_count() or 2))
parser.add_argument("--toolchain-notice", type=Path, action="append", required=True,
                    help="Copyright/runtime exception notices supplied by the cross toolchain")
args = parser.parse_args()
work = args.work.resolve()
downloads = work / "downloads"
downloads.mkdir(parents=True, exist_ok=True)
source = downloads / f"ffmpeg-{VERSION}.tar.xz"

def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()

def fetch(url, destination):
    if not destination.is_file():
        temporary = destination.with_suffix(destination.suffix + ".part")
        with urllib.request.urlopen(url, timeout=90) as response, temporary.open("wb") as target:
            shutil.copyfileobj(response, target)
        temporary.replace(destination)

fetch(f"https://ffmpeg.org/releases/{source.name}", source)
if digest(source) != SOURCE_SHA256:
    raise SystemExit("FFmpeg source checksum mismatch; refusing to build")
signature = downloads / (source.name + ".asc")
key = downloads / "ffmpeg-devel.asc"
fetch(f"https://ffmpeg.org/releases/{signature.name}", signature)
fetch("https://ffmpeg.org/ffmpeg-devel.asc", key)
with tempfile.TemporaryDirectory(prefix="eastwind-ffmpeg-gpg-") as keyring:
    subprocess.run(["gpg", "--batch", "--homedir", keyring, "--import", str(key)], check=True)
    result = subprocess.run(["gpg", "--batch", "--homedir", keyring, "--status-fd", "1", "--verify", str(signature), str(source)], check=True, text=True, stdout=subprocess.PIPE)
    if f"[GNUPG:] VALIDSIG {FINGERPRINT} " not in result.stdout:
        raise SystemExit("Unexpected FFmpeg signing key")

source_dir = work / f"ffmpeg-{VERSION}"
if not source_dir.is_dir():
    with tarfile.open(source) as archive:
        archive.extractall(work, filter="data")
with tarfile.open(source) as archive:
    expected = set()
    for member in archive.getmembers():
        if not member.isfile():
            continue
        path = work / member.name
        expected.add(path.relative_to(source_dir).as_posix())
        stream = archive.extractfile(member)
        if stream is None or not path.is_file() or digest(path) != hashlib.file_digest(stream,"sha256").hexdigest():
            raise SystemExit("Extracted source differs from its signed archive: " + member.name)
    actual = {path.relative_to(source_dir).as_posix() for path in source_dir.rglob("*") if path.is_file()}
    if actual != expected:
        raise SystemExit("Unexpected files in source tree; use a fresh --work directory")
build = work / "build-windows"
build.mkdir(exist_ok=True)
configure = [
    str(source_dir / "configure"),
    "--enable-cross-compile", "--target-os=mingw32", "--arch=x86_64",
    "--cross-prefix=" + args.cross_prefix,
    "--disable-everything", "--disable-autodetect", "--disable-network",
    "--disable-gpl", "--disable-nonfree", "--disable-version3",
    "--disable-shared", "--enable-static", "--disable-debug",
    "--disable-doc", "--disable-ffplay", "--disable-avdevice",
    "--disable-swscale", "--disable-x86asm",
    "--enable-protocol=file,pipe",
    "--enable-demuxer=wav,mp3,mov,flac,ogg,matroska",
    "--enable-decoder=pcm_s16le,pcm_s24le,pcm_s32le,pcm_f32le,pcm_u8,mp3float,aac,flac,vorbis,opus",
    "--enable-parser=mpegaudio,aac,flac,opus,vorbis",
    "--enable-encoder=pcm_s16le", "--enable-muxer=wav",
    "--enable-filter=aresample,aformat,anull,abuffer,abuffersink",
    "--extra-ldflags=-static -static-libgcc",
]
subprocess.run(configure, cwd=build, check=True)
subprocess.run(["make", f"-j{args.jobs}", "ffmpeg.exe", "ffprobe.exe"], cwd=build, check=True)
output = args.output.resolve()
output.mkdir(parents=True, exist_ok=True)
for name in ["ffmpeg.exe", "ffprobe.exe"]:
    shutil.copy2(build / name, output / name)
sources = output / "source"
sources.mkdir(exist_ok=True)
for path in [source, signature, key]:
    shutil.copy2(path, sources / path.name)
shutil.copy2(source_dir / "COPYING.LGPLv2.1", output / "COPYING.LGPLv2.1")
shutil.copy2(source_dir / "LICENSE.md", output / "FFmpeg-LICENSE.md")
(output / "TOOLCHAIN-NOTICES.txt").write_text("\n\n".join(path.read_text() for path in args.toolchain_notice))
manifest = {
    "schemaVersion": 1, "version": VERSION,
    "sourceUrl": f"https://ffmpeg.org/releases/{source.name}",
    "sourceSha256": SOURCE_SHA256, "signingKeyFingerprint": FINGERPRINT,
    "license": "LGPL-2.1-or-later", "networkProtocols": False,
    "configure": configure[1:],
    "tools": {name: {"sha256": digest(output / name), "bytes": (output / name).stat().st_size} for name in ["ffmpeg.exe", "ffprobe.exe"]},
}
(output / "build-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
(output / "BUILD.txt").write_text("Original FFmpeg source; no patches. Standalone command-line programs used through OS pipes.\n" + "\n".join(configure[1:]) + "\nCorresponding source and signature: source/\n")
print(json.dumps({"output": str(output), "tools": manifest["tools"]}))
