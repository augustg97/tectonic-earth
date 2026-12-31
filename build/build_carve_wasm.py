#!/usr/bin/env python3
"""Compile build/carve.c to WebAssembly and put it into web/carve.js (3.37).

  python3 build/build_carve_wasm.py          needs clang and wasm-ld (18 or later)
  node build/carve_test.js                   then holds it against the JavaScript

The bytes sit in carve.js as text, between the two WASM marks, so the page and
its workers fetch one file. Bump CARVE_V in web/app.js after a change.
"""
import base64, os, re, subprocess, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
JS = os.path.join(HERE, "..", "web", "carve.js")
FLAGS = ("--target=wasm32 -O3 -msimd128 -mbulk-memory -mnontrapping-fptoint -ffast-math -fno-math-errno -nostdlib "
         "-fno-builtin-memset -fno-builtin-memcpy -Wl,--no-entry -Wl,-z,stack-size=65536 -Wl,--strip-all").split()


def main():
    with tempfile.TemporaryDirectory() as d:
        out = os.path.join(d, "carve.wasm")
        subprocess.run(["clang", *FLAGS, "-o", out, os.path.join(HERE, "carve.c")], check=True)
        b = open(out, "rb").read()
    s = open(JS, encoding="utf-8").read()
    s, n = re.subn(r"/\*WASM\*/'[^']*'/\*WASM\*/", lambda m: "/*WASM*/'" + base64.b64encode(b).decode() + "'/*WASM*/", s)
    if n != 1:
        raise SystemExit("carve.js: the WASM marks are missing")
    open(JS, "w", encoding="utf-8").write(s)
    print("carve.wasm: %d bytes, in web/carve.js" % len(b))


if __name__ == "__main__":
    main()
