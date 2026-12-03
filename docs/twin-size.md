# How large is the upside-down twin?

A soap bubble shows the light twice: once upright on the convex front, and
once upside down on the concave inside of the far wall. The shader draws both
the same size. This note gives the reasons.

## Geometry

Take a unit sphere seen along −z, with a front-surface point n = (x, y, z),
z > 0. The view ray d = (0, 0, −1) reflects to

    rdF = d − 2 (d·n) n = (2z x, 2z y, 2z² − 1).

The same ray goes on through the thin film to the back wall at
(x, y, −z). There the inward normal is (−x, −y, z), and the reflection is

    rdB = (−2z x, −2z y, 2z² − 1).

So the back face sees at pixel (x, y) what the front face sees at
(−x, −y). The twin is the front image point-reflected through the bubble's
centre (rotated by 180°), with the same Jacobian and hence the same size, for
a distant light and an orthographic view. A film a few hundred nanometres
thick bends and shifts the ray by a negligible amount.

For a light at a finite distance the two images are not quite the same size.
Both mirrors have a focal length of R/2, but the light is a distance D from the
front surface and D + 2R from the far wall. The mirror equation gives the
front (convex) image a magnification of (R/2) / (D + R/2) and the twin
(concave) one of (R/2) / (D + 3R/2), so

    twin : front ≈ (D + R/2) / (D + 3R/2),

which tends to 1 as D grows (0.9 at D = 9.5 R, 0.95 at D = 19.5 R). A window
light across a room is tens of bubble radii away, so the difference is a few
per cent, in line with the photos below. The viewer's own perspective changes
the ratio only at order R/D_view. The shader's room is at infinity (an
environment lookup), so it draws both images the same size.

## Photos

Each photo was high-passed (minus a 6-px Gaussian), then correlated inside
0.75 R with a copy of itself rotated 180° about the bubble centre and scaled
by s from 0.70 to 1.30. The correlation peaks at the scale s where the twin
lands on the front image, so the peak scale is the size ratio twin : front.

| photo | peak scale s (twin : front) | correlation at the peak | mirror control |
|---|---|---|---|
| *Ggb in soap bubble 1* (Brocken Inaglory, CC BY-SA 3.0) | 1.00 | 0.50 | 0.12 |
| *Reflection in a soap bubble* (Brocken Inaglory, CC BY-SA 4.0) | 0.98 (flat to 1.01) | 0.11 | 0.04 |

The mirror control is the same test with a left-right mirror in place of the
rotation; it gives a far weaker match. Source pages are in
[THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md). The photos are not
included.

## In the shader

`environmentBack()` uses the same light size as the front (box size 1.0). In
a render the front and twin highlights both measure 122×124 px at 500 ms and
123×133 px at 1000 ms, centred on the bubble's centre. The twin is dimmer
because its light crosses the film twice: once through the front film at this
pixel (transmission T_F) and once through the film where the ray leaves the
bubble towards the light (T_B there). The shader does not know the film at
that exit point, so it uses this pixel's T_F for both (TF², within a few per
cent of T_F × T_B).
