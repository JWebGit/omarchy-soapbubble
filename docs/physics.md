# The physics behind Soap Bubble

What the shader models, phase by phase. The short version is in the
[README](../README.md); the shader itself is
[`shaders/soapbubble_close.glsl`](../shaders/soapbubble_close.glsl), and
[hole-start.md](hole-start.md) and [twin-size.md](twin-size.md) go deeper on
two details.

## What you are looking at

- **Real interference colours.** The film's thickness is turned into colour
  through a spectral thin-film model, so you get the soft magenta, gold, green
  and blue bands of a real bubble, not a rainbow gradient. Colours are natural and do not
  follow your theme.
- **Drainage and swirl.** Gravity thins the film at the top and thickens it at
  the bottom over the bubble's life: the colour bands slide downward as it
  drains, with slow marbling currents on the way. Plumes of thinner, lighter
  film rise from the bottom, and the drained liquid gathers there as a thick,
  whitish pool whose colours wash out. The bubble sinks slowly and drifts a
  little in the air while it lives (kept inside the window's area).
- **One process drives it all.** Everything you see follows from how thick
  the film is at each point and moment, and the film thins faster and faster
  as it drains. The colours, the dark spots and the moment and place of the pop
  are not timed separately; they all come out of that drainage.
- **Black film.** Near the end the top thins to "black film" (a film so thin it
  reflects almost nothing): first a few black spots, then a dark cap that grows
  downward into the pop. The window light's reflection is deliberately kept
  bright across it, so the light always reads; on a real bubble black film
  would dim it too.
- **The pop starts where soap bubbles pop**: near the top, inside that black
  film, where the film is thinnest (see [hole-start.md](hole-start.md)). A hole
  opens there and its rim, a thin, faint, flapping line of collected water,
  sweeps the sphere: fast through the black film, slower through the thicker coloured
  film (the Taylor–Culick law), so the hole opens unevenly, as a real one does.
  Through the hole you still see the far side of the bubble and its reflection
  until the rim, wrapping round, sweeps that too.
  The film of a real soap bubble this size (about 20 cm) is gone in a few tens
  of milliseconds, too fast to follow, so the sweep is slowed to about a
  quarter of a second: the
  rim is at speed from the first frame and crosses the bubble at a pace you can
  follow. Where it still outruns your
  screen's refresh it is motion-blurred into a soft smear instead of jumping.
  Behind the rim the film breaks into tiny clear droplets and mist that fly
  off, slow down in the air and fall: about a thousand pixel-sized beads that
  rain down briefly next to the rim (the smallest drops fall out of view
  first), a handful of bigger beads from the thick bottom of the film that
  fall out of the frame, and a fine mist that stops close to where it was shed.
- **Reflections that give it depth.** The bubble mirrors a room: a bright
  arched window high up to the left, bent and squeezed towards the edge of the
  sphere the way a real curved mirror bends it, its core blown out to white
  and its edges in the film's colours, a dimmer upside-down copy of that
  window, just as large, on the inside of the far wall (see
  [twin-size.md](twin-size.md)), a faint horizon (lighter
  above, darker below) and a soft light overhead. The reflection shifts a
  little as the bubble sinks and drifts.
- **Your window, then the bubble.** The window's own content shrinks into the
  bubble and fades out completely as it rounds up (a stylised hand-over: a
  real thin film does not refract what is behind it). While it does, the
  bubble also reflects that content (blurred and mirrored), and that reflection
  fades out too, a little earlier. Both fades run on the rounding's own clock
  (0 to 1 over its 0.42 s), spread evenly instead of tied to the film's
  drainage, which stays low and then rises fast and would have snapped a bright
  window dark in about 90 ms. The content's reflection is gone by 0.24 s and
  its ghost by 0.27 s of the default 1.9 s, both before the bubble has
  settled; from then on it is a normal bubble that reflects only the room. A
  close effect only gets the closing window's picture, not the rest of the
  screen, so it could not mirror your desktop or other windows anyway.
- **Clean edges.** The outline, the hole and its rim, the reflections and the
  droplets are anti-aliased to about one pixel, so they stay crisp without
  stair steps or sparkle.


## Timeline

One shader, about 1.9 seconds by default, tuned to stay light on the GPU.
It plays as one continuous motion: the phases overlap, every part eases in and
out smoothly, and something is always moving, so it never steps or pauses:

| Phase                                  | At 1.9 s              |
|----------------------------------------|-----------------------|
| Window rounds into a bubble            | 0 – 0.42 s            |
| Bubble sinks and drifts                | 0.15 s – end          |
| Coloured film drains, swirls, plumes   | 0 – 1.25 s            |
| Black spots, then a growing black cap  | from about 0.7–1.0 s (varies per close), speeding up into the pop |
| Pop: the hole opens, the rim sweeps    | 1.25 – about 1.55 s (front by ~1.48 s, the far wall by ~1.55 s) |
| Droplets and mist linger, fall, fade   | 1.25 – about 1.85 s, each on its own |

A different `duration` scales all phases together: the same bubble plays
faster or slower (the shader cannot read the configured duration, so its motion
blur and droplet lifetimes scale along). Around 1.5 to 3 s looks best; at 0.5 s
the pop is over in about 4–5 frames on a 60 Hz screen.
