"""Stage the Termux QEMU user emulator for an arm64 Android package."""
import os
from pathlib import Path
import subprocess

prefix = Path(os.environ["PREFIX"])
qemu = prefix / "bin/qemu-x86_64"
dest = Path("lib/arm64-v8a")
dest.mkdir(parents=True, exist_ok=True)
files = {"libengine.so": qemu}
names = {}
for line in subprocess.check_output(["ldd", str(qemu)], text=True).splitlines():
    if "not found" in line:
        raise RuntimeError(line)
    if "=> " + str(prefix) + "/" not in line:
        continue
    name, path = line.split("=>")
    path = Path(path.split()[0])
    name = name.strip() or path.name
    short = f"lib{len(files)}.so"
    if len(short) > len(name):
        short = name
    if not short.endswith(".so") or short in files:
        raise RuntimeError(name)
    names[name] = short
    files[short] = path

# Android only extracts lib*.so. Preserve the length of each ELF string.
def padded(value, size):
    assert len(value) < size
    return value.ljust(size, b"\0")

for name, path in files.items():
    data = path.read_bytes()
    for old, new in names.items():
        key = old.encode() + b"\0"
        data = data.replace(key, padded(new.encode(), len(key)))
    key = str(prefix / "lib").encode() + b"\0"
    data = data.replace(key, padded(b"$ORIGIN", len(key)))
    target = dest / name
    target.write_bytes(data)
    target.chmod(0o700)
    print(path.name, "->", name)
