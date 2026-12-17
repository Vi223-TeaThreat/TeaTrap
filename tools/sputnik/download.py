import argparse
import hashlib
import http.client
import re
import shutil
import time
import urllib.request
from pathlib import Path

from model import MODEL_ID, MODEL_REVISION


MODEL_URL = f"https://huggingface.co/{MODEL_ID}/resolve/{MODEL_REVISION}"
WHEEL = "torch-2.8.0+cu128-cp312-cp312-win_amd64.whl"
WHEEL_URL = f"https://download-r2.pytorch.org/whl/cu128/{WHEEL.replace('+', '%2B')}"
MODEL_SHA256 = "dd924a11b4c220f385b51ffa522daea7c9f3d850e31b162bb5661df483c6d3ee"
WHEEL_SHA256 = "0ad925202387f4e7314302a1b4f8860fa824357f9b1466d7992bf276370ebcff"
MODEL_SIZE = 3_087_467_144
QWEN3_URL = "https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-bnb-4bit/resolve/f12db89cd5156e090618dded9b4367f23f8f3b33"
QWEN3_SHA256 = "f632ab95da1d8f307237094aca7c7dfa9e416b6d2f87bdd8ecda6dadfedb204d"
QWEN3_SIZE = 2_653_133_894
QWEN3_8B_URL = "https://huggingface.co/unsloth/Qwen3-8B-bnb-4bit/resolve/1deaf68f694c40dbce295da300851729d759b21a"
QWEN3_8B_SIZE = 6_073_558_089
QWEN3_8B_SHA256 = "2d7930212c1a43efade360fa2d66cc0188ebda793b08fb4f8ec1143299147381"
WHEEL_SIZE = 3_461_384_651
BLOCK_SIZE = 16 * 1024 * 1024


def checksum(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def download(url, destination, size, digest, retries=5):
    destination.parent.mkdir(parents=True, exist_ok=True)
    if destination.exists() and destination.stat().st_size == size and checksum(destination) == digest:
        return
    partial = destination.with_suffix(destination.suffix + ".part")
    offset = partial.stat().st_size if partial.exists() else 0
    if offset > size:
        partial.replace(partial.with_suffix(".invalid"))
        offset = 0
    if offset:
        print(f"{destination.name}: resuming at {offset / 2**20:.1f} MiB", flush=True)
    consecutive_errors = 0
    last_report = time.monotonic()
    while offset < size:
        end = min(offset + BLOCK_SIZE, size) - 1
        request = urllib.request.Request(url, headers={"Range": f"bytes={offset}-{end}"})
        previous = offset
        try:
            with urllib.request.urlopen(request, timeout=25) as response:
                match = re.fullmatch(r"bytes (\d+)-(\d+)/(\d+)", response.headers.get("Content-Range", ""))
                if response.status != 206 or not match or tuple(map(int, match.groups())) != (offset, end, size):
                    raise OSError("The server returned an unexpected range.")
                with partial.open("ab") as file:
                    while offset <= end:
                        chunk = response.read(min(128 * 1024, end - offset + 1))
                        if not chunk:
                            raise EOFError("Connection closed before the end of the block.")
                        file.write(chunk)
                        offset += len(chunk)
            consecutive_errors = 0
        except (OSError, EOFError, http.client.HTTPException) as error:
            offset = partial.stat().st_size if partial.exists() else 0
            consecutive_errors = 0 if offset > previous else consecutive_errors + 1
            if consecutive_errors >= retries:
                raise RuntimeError(f"{destination.name}: stopped at {offset / 2**20:.1f} MiB. "
                                   "Run setup again to resume.") from error
            time.sleep(min(consecutive_errors + 1, 5))
        if time.monotonic() - last_report >= 10:
            print(f"{destination.name}: {offset / 2**20:.1f}/{size / 2**20:.1f} MiB", flush=True)
            last_report = time.monotonic()
    if checksum(partial) != digest:
        partial.replace(partial.with_suffix(".invalid"))
        raise RuntimeError(f"{destination.name}: checksum mismatch. Run setup again for a fresh download.")
    partial.replace(destination)
    print(f"{destination.name}: verified", flush=True)


def download_model(folder, url=MODEL_URL, size=MODEL_SIZE, digest=MODEL_SHA256, extra_files=()):
    folder.mkdir(parents=True, exist_ok=True)
    for name in ("config.json", "generation_config.json", "tokenizer_config.json",
                 "tokenizer.json", "vocab.json", "merges.txt", *extra_files):
        destination = folder / name
        partial = destination.with_suffix(destination.suffix + ".part")
        for attempt in range(3):
            try:
                with urllib.request.urlopen(f"{url}/{name}", timeout=25) as response, partial.open("wb") as file:
                    expected = response.headers.get("Content-Length")
                    shutil.copyfileobj(response, file)
                    if expected is not None and file.tell() != int(expected):
                        raise EOFError(f"{name}: download incomplete.")
                partial.replace(destination)
                break
            except (OSError, EOFError, http.client.HTTPException):
                if attempt == 2:
                    raise
                time.sleep(2)
    download(f"{url}/model.safetensors", folder / "model.safetensors", size, digest)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("asset", choices=("wheel", "model", "qwen3", "qwen3-8b"))
    parser.add_argument("folder", type=Path)
    args = parser.parse_args()
    if args.asset == "wheel":
        download(WHEEL_URL, args.folder / WHEEL, WHEEL_SIZE, WHEEL_SHA256)
    elif args.asset == "model":
        download_model(args.folder)
    elif args.asset == "qwen3":
        download_model(args.folder, QWEN3_URL, QWEN3_SIZE, QWEN3_SHA256, ("chat_template.jinja",))
    else:
        download_model(args.folder, QWEN3_8B_URL, QWEN3_8B_SIZE, QWEN3_8B_SHA256,
                       ("chat_template.jinja", "special_tokens_map.json", "added_tokens.json"))


if __name__ == "__main__":
    main()
