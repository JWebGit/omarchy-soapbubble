#!/usr/bin/env python3
"""Renders the close shader offline (GLES 3.2 via EGL, e.g. Mesa; no display needed) over a set of
edge cases (sizes, positions, light/white/dark/translucent/clear windows) and several seeds, and checks:
- 8-bit target (what the compositor uses): premultiplied colour (rgb <= alpha), nothing drawn outside the
  window's box, the window itself at progress 0 and nothing left at 1;
- float target, with the shader's final min(..., 1) clamp removed so it cannot hide anything: every value is
  finite (no NaN/Inf) and within [0, 1 + 1e-3] before the clamp;
- inside the film block, whose own clamp/min/max would swallow a NaN on some drivers: a probe in the float pass
  checks the film colour, the light and the alpha for NaN/Inf before the exposure shoulder and before the clip
  to white (a self-test first makes sure the probe catches an injected NaN).
Usage: render_check.py SHADER"""
import ctypes, os, sys
os.environ.setdefault("PYOPENGL_PLATFORM", "egl")
os.environ.setdefault("EGL_PLATFORM", "surfaceless")
import numpy as np
from OpenGL import EGL, GL

VS = """#version 320 es
precision highp float;
out vec2 v_texcoord;
void main() {
    vec2 p = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
    v_texcoord = vec2(p.x, 1.0 - p.y);
    gl_Position = vec4(p * 2.0 - 1.0, 0, 1);
}"""

def context(w, h):
    dpy = EGL.eglGetDisplay(EGL.EGL_DEFAULT_DISPLAY)
    EGL.eglInitialize(dpy, ctypes.c_int(), ctypes.c_int())
    attrs = (ctypes.c_int * 15)(EGL.EGL_SURFACE_TYPE, EGL.EGL_PBUFFER_BIT, EGL.EGL_RENDERABLE_TYPE, 0x0040,
                                EGL.EGL_RED_SIZE, 8, EGL.EGL_GREEN_SIZE, 8, EGL.EGL_BLUE_SIZE, 8, EGL.EGL_ALPHA_SIZE, 8, EGL.EGL_NONE, 0, 0)
    cfg = (EGL.EGLConfig * 1)(); n = ctypes.c_int()
    EGL.eglChooseConfig(dpy, attrs, cfg, 1, n)
    if not n.value: raise SystemExit("no GLES 3 EGL config")
    EGL.eglBindAPI(EGL.EGL_OPENGL_ES_API)
    ctx = EGL.eglCreateContext(dpy, cfg[0], EGL.EGL_NO_CONTEXT, (ctypes.c_int * 3)(EGL.EGL_CONTEXT_CLIENT_VERSION, 3, EGL.EGL_NONE))
    surf = EGL.eglCreatePbufferSurface(dpy, cfg[0], (ctypes.c_int * 5)(EGL.EGL_WIDTH, w, EGL.EGL_HEIGHT, h, EGL.EGL_NONE))
    EGL.eglMakeCurrent(dpy, surf, surf, ctx)

def program(src):
    def sh(kind, s):
        o = GL.glCreateShader(kind); GL.glShaderSource(o, s); GL.glCompileShader(o)
        if not GL.glGetShaderiv(o, GL.GL_COMPILE_STATUS): raise SystemExit(GL.glGetShaderInfoLog(o).decode())
        return o
    p = GL.glCreateProgram(); GL.glAttachShader(p, sh(GL.GL_VERTEX_SHADER, VS)); GL.glAttachShader(p, sh(GL.GL_FRAGMENT_SHADER, src))
    GL.glLinkProgram(p); GL.glUseProgram(p); return p

CLAMP = "fragColor = min(outc, vec4(1.0));"
# NaN/Inf probe for the float pass: the film block clamps its own result (shoulder, clip to white), and on some software renderers
# a clamp of NaN gives a finite number, so the final output alone cannot show a NaN made inside the film block
PROBE_MARK = -7777.0
PROBE = [("void main() {", "float gProbe = 0.0;\nbool bad3(vec3 v) { return any(isnan(v)) || any(isinf(v)); }\nvoid main() {"),
         ("        vec3 room = max(1.0 - col, vec3(1e-3)), kn = 0.75 * room;",
          "        if (bad3(col) || bad3(hl) || isnan(a) || isinf(a)) gProbe = 1.0;\n"
          "        vec3 room = max(1.0 - col, vec3(1e-3)), kn = 0.75 * room;"),
         ("        vec3 u = clamp(col / max(a, 1e-5), 0.0, 1.0);",
          "        if (bad3(col) || isnan(a) || isinf(a)) gProbe = 1.0;\n"
          "        vec3 u = clamp(col / max(a, 1e-5), 0.0, 1.0);"),
         (CLAMP, f"fragColor = gProbe > 0.5 ? vec4({PROBE_MARK}) : outc;")]   # also drops the final clamp
INJECT = ("        float trans = dot(TF * TB, vec3(0.3333));",
          "        col += vec3(sqrt(progress - 2.0));\n        float trans = dot(TF * TB, vec3(0.3333));")

def instrument(src, inject=False):
    for a, b in ([INJECT] if inject else []) + PROBE:
        if src.count(a) != 1: raise SystemExit(f"render_check: probe anchor not found once in the shader: {a.strip()}")
        src = src.replace(a, b)
    return src
SW, SH = 1280, 720
CASES = [("normal", (240, 120, 800, 480), "light"), ("white", (240, 120, 800, 480), "white"),
         ("dark", (240, 120, 800, 480), "dark"), ("tiny 6x6", (600, 300, 6, 6), "light"),
         ("60x60", (600, 300, 60, 60), "light"), ("thin 80x400", (600, 160, 80, 400), "light"),
         ("strip 1200x60", (40, 300, 1200, 60), "light"), ("fullscreen", (0, 0, SW, SH), "light"),
         ("fullscreen white", (0, 0, SW, SH), "white"), ("off-screen left", (-300, 100, 700, 400), "light"),
         ("past right edge", (900, 100, 700, 400), "light"), ("translucent", (240, 120, 800, 480), "translucent"),
         ("clear", (240, 120, 800, 480), "clear")]
SEEDS = [0.0, 0.37, 0.71, 0.999]
PS = [i / 32 for i in range(33)] + [0.64 + 0.01 * i for i in range(19)]   # plus the pop and the rim sweep (0.64-0.82), densely

def window(case):
    """Upload this case's window snapshot and set window_rect; returns (texture, outside-the-box mask)."""
    name, (x, y, w, h), kind = case
    tex = np.zeros((SH, SW, 4), np.uint8)
    x0, y0, x1, y1 = max(x, 0), max(y, 0), min(x + w, SW), min(y + h, SH)
    fill, rows = {"light": ((200, 205, 215, 255), (30, 30, 40, 255)), "white": ((255, 255, 255, 255), (0, 0, 0, 255)),
                  "dark": ((12, 12, 14, 255), (200, 200, 200, 255)), "translucent": ((86, 88, 93, 110), (30, 30, 40, 255)),
                  "clear": ((0, 0, 0, 0), (30, 30, 40, 255))}[kind]
    tex[y0:y1, x0:x1] = fill
    tex[y0:y1:9, x0:x1] = rows                          # opaque "text" rows
    GL.glTexImage2D(GL.GL_TEXTURE_2D, 0, GL.GL_RGBA8, SW, SH, 0, GL.GL_RGBA, GL.GL_UNSIGNED_BYTE, tex)
    GL.glUniform4f(GL.glGetUniformLocation(GL.glGetIntegerv(GL.GL_CURRENT_PROGRAM), "window_rect"), x / SW, y / SH, w / SW, h / SH)
    outside = np.ones((SH, SW), bool); outside[y0:y1, x0:x1] = False
    return tex, outside

def setup(prog):
    GL.glUseProgram(prog)
    GL.glUniform1i(GL.glGetUniformLocation(prog, "tex"), 0)
    GL.glUniform2f(GL.glGetUniformLocation(prog, "surface_size"), float(SW), float(SH))

def frame(prog, sd, p, kind):
    GL.glUniform1f(GL.glGetUniformLocation(prog, "seed"), sd)
    GL.glUniform1f(GL.glGetUniformLocation(prog, "progress"), p)
    GL.glDrawArrays(GL.GL_TRIANGLES, 0, 3)
    return np.frombuffer(GL.glReadPixels(0, 0, SW, SH, GL.GL_RGBA, kind), np.float32 if kind == GL.GL_FLOAT else np.uint8).reshape(SH, SW, 4)[::-1]

def main(path):
    src = open(path).read()
    if CLAMP not in src: raise SystemExit(f"render_check: the shader's final clamp line changed (expected: {CLAMP})")
    context(SW, SH)
    prog = program(src)
    raw = program(instrument(src))                 # the same shader without the final clamp, with the film-block probe
    blind = program(instrument(src, inject=True))  # self-test: a NaN on every film pixel must be caught
    GL.glBindVertexArray(GL.glGenVertexArrays(1)); GL.glViewport(0, 0, SW, SH); GL.glDisable(GL.GL_BLEND)
    GL.glBindTexture(GL.GL_TEXTURE_2D, GL.glGenTextures(1))
    for k, v in ((GL.GL_TEXTURE_MIN_FILTER, GL.GL_LINEAR), (GL.GL_TEXTURE_MAG_FILTER, GL.GL_LINEAR),
                 (GL.GL_TEXTURE_WRAP_S, GL.GL_CLAMP_TO_EDGE), (GL.GL_TEXTURE_WRAP_T, GL.GL_CLAMP_TO_EDGE)):
        GL.glTexParameteri(GL.GL_TEXTURE_2D, k, v)
    bad = []
    # 8-bit target: what the compositor sees
    setup(prog)
    for case in CASES:
        name = case[0]
        tex, outside = window(case)
        for sd in SEEDS:
            for p in PS:
                f = frame(prog, sd, p, GL.GL_UNSIGNED_BYTE).astype(int)
                if outside.any() and f[outside].max() > 0: bad.append(f"{name} seed {sd} p {p:.3f}: drawn outside the window")
                if (f[..., :3].max(-1) > f[..., 3] + 1).any(): bad.append(f"{name} seed {sd} p {p:.3f}: rgb > alpha (not premultiplied)")
                if p == 1.0 and f[..., 3].max() > 0: bad.append(f"{name} seed {sd}: not transparent at the end")
                if p == 0.0 and np.abs(f - tex.astype(int)).max() > 24 and name != "tiny 6x6":
                    bad.append(f"{name} seed {sd}: progress 0 is not the window ({np.abs(f - tex.astype(int)).max()})")
    # float target, clamp removed: raw values, per case (its own window texture) and per seed
    fb = GL.glGenFramebuffers(1); GL.glBindFramebuffer(GL.GL_FRAMEBUFFER, fb)
    rb = GL.glGenRenderbuffers(1); GL.glBindRenderbuffer(GL.GL_RENDERBUFFER, rb)
    GL.glRenderbufferStorage(GL.GL_RENDERBUFFER, GL.GL_RGBA32F, SW, SH)
    GL.glFramebufferRenderbuffer(GL.GL_FRAMEBUFFER, GL.GL_COLOR_ATTACHMENT0, GL.GL_RENDERBUFFER, rb)
    if GL.glCheckFramebufferStatus(GL.GL_FRAMEBUFFER) != GL.GL_FRAMEBUFFER_COMPLETE:
        raise SystemExit("render_check: no float render target (needed for the NaN/Inf check)")
    setup(blind); window(CASES[0])
    f = frame(blind, SEEDS[0], 0.3, GL.GL_FLOAT)
    if not (f == PROBE_MARK).any() and np.isfinite(f).all():
        bad.append("self-test: an injected NaN in the film block was not caught (the probe is blind)")
    setup(raw)
    top = 0.0
    for case in CASES:
        name = case[0]
        window(case)
        for sd in SEEDS[:2]:
            for p in PS:
                f = frame(raw, sd, p, GL.GL_FLOAT)
                if (f == PROBE_MARK).any(): bad.append(f"{name} seed {sd} p {p:.3f}: NaN/Inf inside the film block"); continue
                if not np.isfinite(f).all(): bad.append(f"{name} seed {sd} p {p:.3f}: NaN/Inf before the clamp"); continue
                top = max(top, float(f.max()))
                if f.max() > 1.0 + 1e-3 or f.min() < -1e-6:
                    bad.append(f"{name} seed {sd} p {p:.3f}: value outside [0, 1] before the clamp ({f.min():.3f}..{f.max():.3f})")
    print(f"render_check: {len(CASES)} windows x {len(SEEDS)} seeds x {len(PS)} frames (8-bit), "
          f"{len(CASES)} x {len(SEEDS[:2])} x {len(PS)} raw float frames; max raw value {top:.4f}")
    for b in bad[:20]: print(b, file=sys.stderr)
    return 1 if bad else 0

if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
