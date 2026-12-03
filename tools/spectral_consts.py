#!/usr/bin/env python3
"""Generate the spectral tables of shaders/soapbubble_close.glsl (LAM, NW, WRGB).

35 bins of 10 nm over 380-730 nm (centres 385..725 nm). Per bin: the integral of the
CIE 1931 2-degree colour matching functions times the D65 illuminant (1 nm steps,
D65 linearly interpolated from the 5 nm CIE table, trapezoid inside each bin),
normalised so a perfect reflector has Y = 1, then converted with the sRGB
XYZ -> linear-RGB matrix. A last per-channel scale makes a perfect reflector exactly
(1, 1, 1). NW is the refractive index of water at 20 C (Cauchy fit n = A + B/lambda^2).

Needs: numpy and colour-science (the shipped tables were made with colour-science 0.4.7).
Usage:
  tools/spectral_consts.py           print the GLSL constants
  tools/spectral_consts.py --check   compare them with the shader (exit 1 if they differ)
"""
import sys
import warnings
from pathlib import Path

import numpy as np

warnings.filterwarnings("ignore")
import colour  # noqa: E402


def tables():
    cmfs = colour.MSDS_CMFS["CIE 1931 2 Degree Standard Observer"]
    d65 = colour.SDS_ILLUMINANTS["D65"]
    lam = np.arange(380, 731, 1.0)
    xyz = cmfs[lam]
    d = np.interp(lam, d65.wavelengths, d65.values)
    step = 10
    centres = np.arange(380 + step / 2, 730, step)
    w_xyz = []
    for c in centres:
        m = (lam >= c - step / 2) & (lam <= c + step / 2)
        w = np.where((lam == c - step / 2) | (lam == c + step / 2), 0.5, 1.0)[m]
        w_xyz.append(((xyz[m] * d[m, None]) * w[:, None]).sum(0))
    w_xyz = np.array(w_xyz) / np.array(w_xyz)[:, 1].sum()
    w_rgb = w_xyz @ colour.RGB_COLOURSPACES["sRGB"].matrix_XYZ_to_RGB.T
    w_rgb /= w_rgb.sum(0)
    n = 1.3242 + 0.003078 / (centres / 1000.0) ** 2
    return centres, n, w_rgb


def glsl():
    centres, n, w = tables()
    rows = [f"vec3({r:.6f}, {g:.6f}, {b:.6f})" for r, g, b in w]
    return "\n".join([
        f"const int NS = {len(centres)};",
        "const float LAM[NS] = float[NS](" + ", ".join(f"{c:.1f}" for c in centres) + ");",
        "const float NW[NS] = float[NS](" + ", ".join(f"{x:.5f}" for x in n) + ");",
        "const vec3 WRGB[NS] = vec3[NS](\n    "
        + ",\n    ".join(", ".join(rows[i:i + 3]) for i in range(0, len(rows), 3)) + ");",
    ]) + "\n"


if __name__ == "__main__":
    out = glsl()
    if sys.argv[1:] == ["--check"]:
        shader = (Path(__file__).resolve().parent.parent / "shaders/soapbubble_close.glsl").read_text()
        ok = all(line in shader for line in out.splitlines())
        print("spectral tables match the shader" if ok else "spectral tables DIFFER from the shader")
        sys.exit(0 if ok else 1)
    sys.stdout.write(out)
