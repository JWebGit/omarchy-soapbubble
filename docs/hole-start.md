# Where does the hole start?

A soap film breaks where it is thinnest. In a bubble floating in the air,
gravity drains the film downwards, so the thinnest film is at the top.
Evaporation then does the final thinning there: it, not drainage, grows the
black film and sets when the bubble bursts (it does not move the spot). That
is where the *black film* forms, a film so thin (tens of nanometres or less)
that it reflects almost nothing. Experiments on soap films and soap bubbles
find the burst "always at the top, where the film is the thinnest and where
the black film is located". Inside that black film the exact spot is chance:
a hole opens when a thermal fluctuation or a speck of dust makes a big enough
gap, and from then on surface tension pulls it open.

The shader follows this. The drainage that makes the colours also makes a
black cap that grows from the top (here drainage stands in for evaporation
too). The film ruptures at the first of eight
candidate points near the top to reach the critical thickness. Measured over
12 seeds just before the pop:

- the hole is always inside the black cap, never at its edge (it starts
  between half and nine tenths of the cap's radius away from the edge¹);
- it starts in the thinnest 0.03–2 % of the visible film: in the thinnest
  "Newton black" film (~6 nm) in 5 seeds, and in "common black" film (~30 nm)
  in the others. Both look the same: black.
- it is not exactly at the model's own thinnest spot: only the eight
  candidate points are searched (about 17° × 13° apart), so the hole starts
  a few degrees from that spot (over 200 seeds: median 6°, at most about
  14°). That spot reached the critical thickness a little earlier, from
  0 to about 0.3 s before the pop (median about 70 ms). Real holes start at
  a random point in the thinnest zone, not at its single thinnest point, so
  this is within what real bubbles do.

(Bubbles sitting on water with little soap often break near their foot
instead, where the cap meets the water. A free bubble has no foot.)

Sources:

- de Vries, Recueil 77 (1958), doi:10.1002/recl.19580770412: rupture
  "always takes place in the thinnest part".
- Pasquet et al., Soft Matter 20, 2374 (2024), doi:10.1039/d3sm01629c: giant
  soap films burst from the top; evaporation sets their lifetime.
- Aurégan & Deike, *Drainage and lifetime of thin liquid films: the role of
  salinity and convective evaporation*, J. Fluid Mech. 1012, A18 (2025),
  doi:10.1017/jfm.2025.10175: the burst is at the top, in the black film. The
  quote is about vertical films in a frame; the same paragraph calls it a
  common behaviour of heavily contaminated bubbles and soap films too. Here
  too evaporation, not drainage, sets the final thinning and the black film's
  growth.
- Kashchiev & Exerowa, J. Colloid Interface Sci. 77 (1980),
  doi:10.1016/0021-9797(80)90323-9: black-film rupture by hole nucleation.
- Poulain, Villermaux & Bourouiba, J. Fluid Mech. 851 (2018) 636,
  doi:10.1017/jfm.2018.471: surface bubbles break near the foot (more than
  80 % of about 900 bursts).

¹ In the measurement the cap's radius is the equivalent radius of all
black pixels (separate black spots included), and the distance runs from the
hole to the nearest non-black pixel. Both make the ratio conservative: if
anything, the hole is deeper inside the cap.
