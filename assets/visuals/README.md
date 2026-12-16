# Laine visual keyframes

The "See your cycle" and "How baby looks now" visualizers cross-fade between these renders
(`lib/ui/visuals/anatomical_scrubber.dart`). Only the current and adjacent frames are decoded.

Format for every file: square **640 × 640 WebP**, quality 82, **under 90 KB**, dark plum
background (about `#26161E`) so the rounded frame and vignette blend in Dawn and Dusk.

## Cycle (`cycle/`) — bundled

| File | Phase |
| --- | --- |
| `01_period.webp` | Period: lining shedding |
| `02_early_follicular.webp` | Early follicular: early follicles |
| `03_late_follicular.webp` | Late follicular: dominant follicle |
| `04_ovulation.webp` | Ovulation: egg release |
| `05_early_luteal.webp` | Early luteal: corpus luteum |
| `06_late_luteal.webp` | Late luteal: pre-period shift |

## Pregnancy (`pregnancy/`) — drop-in

Add any of these (at least two) and the pregnancy visualizer switches from the drawn
silhouette to the 3D scrubber automatically, no code change needed:

`w04.webp`, `w06.webp`, `w08.webp`, `w10.webp`, `w12.webp`, `w16.webp`, `w20.webp`,
`w24.webp`, `w30.webp`, `w40.webp`

To convert a PNG or JPG: `cwebp -q 82 -resize 640 640 input.png -o w10.webp`.
