# Third-party notices

`shaders/soapbubble_close.glsl` contains small pieces adapted from the
following MIT-licensed work.

## Hash without Sine — David Hoskins

`hash12`, `hash32` — https://www.shadertoy.com/view/4djSRW

```
MIT License
Copyright (c) 2014 David Hoskins.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## 2D distance functions — Inigo Quilez

`sdRoundBox` (rounded box signed distance), simplified to one corner radius,
from https://iquilezles.org/articles/distfunctions2d/ (reference shader
https://www.shadertoy.com/view/4llXD7, MIT License, Copyright © Inigo Quilez;
same terms as above).

## Reference photos (not included)

`docs/twin-size.md` cites two photos from Wikimedia Commons as evidence for
the size of the reflections. They are not part of this repository; see them
at their source pages:

- *Reflection in a soap bubble* by Brocken Inaglory, CC BY-SA 4.0 —
  https://commons.wikimedia.org/wiki/File:Reflection_in_a_soap_bubble.jpg
- *Ggb in soap bubble 1* by Brocken Inaglory, CC BY-SA 3.0 —
  https://commons.wikimedia.org/wiki/File:Ggb_in_soap_bubble_1.jpg

## Data

The thin-film colour tables are computed from the CIE 1931 2° standard
observer and the CIE D65 illuminant (published standard data) and the sRGB
matrix of IEC 61966-2-1, by `tools/spectral_consts.py`, which takes them from
the [colour-science](https://www.colour-science.org/) Python package
(BSD-3-Clause; not included, only used to generate the numbers).
