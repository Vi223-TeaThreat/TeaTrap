import msvcrt
import subprocess
import sys
from pathlib import Path

from download import WHEEL, WHEEL_SHA256, WHEEL_SIZE, WHEEL_URL, download, download_model


LOCAL = Path(__file__).parent / ".local"


def install():
    ready = LOCAL / "packages.ready"
    if not ready.exists():
        wheel = LOCAL / WHEEL
        download(WHEEL_URL, wheel, WHEEL_SIZE, WHEEL_SHA256)
        pip = [sys.executable, "-m", "pip", "install", "--disable-pip-version-check"]
        subprocess.run([*pip, "pip>=25.3"], check=True)
        subprocess.run(
            [*pip, str(wheel), "transformers==4.55.4", "peft==0.17.1",
             "huggingface_hub<1", "--resume-retries", "10"], check=True,
        )
        ready.touch()
    base = LOCAL / "base-model"
    if not (base / "model.safetensors").exists():
        download_model(base)


if __name__ == "__main__":
    LOCAL.mkdir(exist_ok=True)
    with (LOCAL / "setup.lock").open("a+b") as lock:
        try:
            msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
        except OSError:
            sys.exit("Sputnik setup is already running.")
        install()
