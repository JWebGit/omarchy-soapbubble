#!/usr/bin/env python3
"""The shader's code (comments and blank lines stripped) must match tests/shader-code.sha256, the build that was
reviewed and tested on real hardware. Editing comments is free; a code change needs a new checksum
(--update) and should go through the same review. Usage: shader_code.py --check | --update | --print [file]"""
import hashlib, pathlib, sys
ROOT = pathlib.Path(__file__).resolve().parent.parent
SUM = ROOT / "tests" / "shader-code.sha256"

def code(text):
    out = []
    for line in text.splitlines():
        if line.startswith("// @duration"):
            out.append(line.strip()); continue
        c = line.split("//", 1)[0].rstrip()
        if c.strip():
            out.append(c)
    return "\n".join(out) + "\n"

def digest(path):
    return hashlib.sha256(code(pathlib.Path(path).read_text()).encode()).hexdigest()

if __name__ == "__main__":
    mode = sys.argv[1] if len(sys.argv) > 1 else "--check"
    path = sys.argv[2] if len(sys.argv) > 2 else ROOT / "shaders" / "soapbubble_close.glsl"
    d = digest(path)
    if mode == "--print":
        print(d)
    elif mode == "--update":
        SUM.write_text(d + "  shaders/soapbubble_close.glsl (code only, comments stripped)\n"); print(d)
    else:
        want = SUM.read_text().split()[0]
        if d != want:
            print(f"shader code changed: {d} != {want}", file=sys.stderr); sys.exit(1)
