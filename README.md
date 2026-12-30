# TIPE 2007 — Schelling's model of segregation

*« Le modèle de Schelling et la ségrégation résidentielle »* — a 2006–2007 TIPE (French CPGE
personal project) by **Nicolas Cordier**, whose declared subject on the fiche synoptique was
**« Évolution ségrégative »**: a numerical study of **residential segregation**.

The original 2007 OCaml sources are intentionally **not kept in this repository** — only the
AI-modernized version and its documentation are (see below).

## The problem

In 1971 Thomas Schelling showed that a city can segregate into large homogeneous
neighborhoods even when nobody wants that: if each household only mildly prefers some
neighbors similar to itself, the collective outcome is strong segregation anyway —
"micromotives do not imply macrobehavior".

The model is a square grid "city". Each cell is an empty home (`0`) or is occupied by one
of two groups (`1` / `2`). A household is **satisfied** when enough of its 8 neighbors
belong to the same group; otherwise it moves to a random empty home. Starting from a
perfectly mixed city, what happens?

```
segregation index S = average over occupied cells of (same-group neighbors / total neighbors),
                      counting cells with no occupied neighbors as 0
```

S is a descriptive local average, not a normalized segregation index. It is typically near
0.5 in a balanced, well-mixed 50/50 city, and large same-group clusters push it toward 1.
Neither value alone proves a particular global arrangement; comparisons are most meaningful
at similar group proportions and vacancy rates.

## The original 2007 code (not in this repository)

In 2007 the project was an interactive toplevel script using the stdlib of the time
(`#use "C:/Program Files/Objective Caml/lib/..."`, `#load "graphics.cma"`; the fiche calls it
Caml Light, the surviving source is Objective Caml 3.x). It built the
city — random or checkerboard fill (in the checkerboard the 4 corners were left empty),
then a fixed number of homes emptied at random — placed new arrivals into random empty
cells, counted the 8 neighbors, and defined satisfaction with hardcoded thresholds
(a = occupied neighbors, b = same-color neighbors: satisfied if a = 0, else b ≥ 1 for
a < 3, b ≥ 2 for a < 6, b ≥ 3 otherwise). But in this archived file the script stops
there — no generation loop, nobody moves. The fiche synoptique describes per-iteration
updates of the two matrices and a list of dissatisfied households, so the interactive
session went further than this surviving file; the code only ran on the OCaml 3.x/4.0
toplevel of the time anyway.

The fiche synoptique announced more than the surviving code implements: parameters for the
number of colors, the per-type population proportions, per-type satisfaction criteria and a
freely chosen neighborhood size; a second matrix of neighbor-count vectors updated each
iteration (declared as `satisfaction` in the code, never used); and two segregation
criteria — the mean percentage of similar neighbors and the percentage of inhabitants whose
neighbors are *all* similar to themselves. The surviving code implements only the
immediate 3×3 neighborhood, two colors at 50/50 and a single satisfaction criterion —
and no segregation measure at all (the modernized `schelling.ml` adds the first of the
two criteria).

## What the AI modernization changed: `schelling.ml`

`schelling.ml` keeps the same model, with the original function names where possible
(`nouveaux_arrivants`, `satisfait`, `afficher`) and shortened equivalents elsewhere
(`remplir_ville_alea` → `remplir_alea`, `remplir_ville_quadrillage` → `remplir_quadrillage`,
`vider_ville` → `vider`, `liste_voisins` → `compte_voisins`),
rewritten as a standalone program that compiles with any OCaml ≥ 4.08 using
only the standard library:

| change | original (2007) | `schelling.ml` (AI-modernized) |
|---|---|---|
| Build / stdlib | toplevel directives with Windows-only `#use` paths, `#load "graphics.cma"`; does not compile on OCaml ≥ 4 | plain `ocamlopt schelling.ml -o schelling`; modern stdlib (`Random.int`, `Array.length`, `Array.iteri`, …) |
| Simulation | none in the archived file — it stops after setup (the fiche describes the per-iteration updates of the full session) | full loop: each generation, arrivals are placed, then every dissatisfied household moves to a random empty home; moves and segregation index printed per generation; run stops at equilibrium, when the grid is full, or at `--gens` |
| Satisfaction rule | hardcoded neighbor counts (b ≥ 1 / 2 / 3 depending on a) | one fraction parameter: `same/total ≥ --seuil` (default 0.5) |
| Robustness | `nouveaux_arrivants` crashes once empty homes run out (`Random.int 0`) | arrivals clamped to the number of empty homes; `--seed` for reproducible runs; CLI options for size, init, empty %, arrivals, generations, seuil, output |
| Output | text grid only (Graphics loaded but never used) | text grid + per-generation stats, `--svg DIR` (one SVG image per generation), `--html FILE` (standalone animated page) — replacing `graphics.cma`, which no longer exists on modern Windows OCaml |

Verified by compiling with OCaml 5.3.0 and running the test suite (results below); two runs
with the same `--seed` produce byte-identical stats.

## Results (40×40, checkerboard, 10% emptied, seed 42 — reproduced by the commands below)

| seuil | arrivals/gen | S at gen 0 | S final | stops at | interpretation |
|-------|--------------|-----------|---------|----------|----------------|
| 0.3 | 0 | 0.492 | 0.523 | gen 17 (equilibrium) | mild preference → almost no segregation |
| 0.5 | 0 | 0.492 | **0.883** | gen 19 (equilibrium) | half preference → strong clustering |
| 0.3 | 5 | 0.492 | 0.608 | gen 33 (city full) | arrivals keep filling the empty homes |
| 0.5 | 5 | 0.492 | **0.866** | gen 33 (city full) | same clustering, then saturation |
| 0.8 | 5 | 0.492 | 0.501 | gen 33 (city full) | very few are initially satisfied → churning until saturation |

Even a 50% preference takes the city from 0.49 (mixed) to ≈0.9 (clustered) in under twenty
generations — Schelling's point, reproduced numerically. The 2007 fiche synoptique reported
a critical value of 0.35 for the fraction of similar neighbors, which sits between the 0.3
row above (almost no segregation) and the 0.5 row (strong clustering).

## Try it live

Open [`index.html`](index.html) in any browser — or the deployed GitHub Pages site — for a
standalone page about the project with a **live JavaScript port** of `schelling.ml`: same
rules, canvas rendering, segregation chart, and controls for size, seuil, empty %, arrivals,
init, seed and speed. Reset replays the same seeded run; Step pauses automatic playback and
advances one generation.

## Repository layout

| file | what it is |
|------|------------|
| `README.md` | this file |
| `index.html` | project webpage + live demo (served by GitHub Pages) |
| `schelling.ml` | the AI-modernized OCaml program (stdlib only, OCaml ≥ 4.08) |
| `tests/` | dependency-free Node tests for the OCaml CLI and the browser demo |
| `.github/workflows/ci.yml` | compiles the OCaml program and runs both test suites |
| `.gitignore` | keeps build artifacts out of the repo |

## Running the OCaml code

```
ocamlopt schelling.ml -o schelling
./schelling --size 40 --gens 100 --seuil 0.5 --seed 42 --html out.html --svg out_svg/
```

Options: `--size n`, `--init checker|random`, `--empty-pct p`, `--arrivals k`,
`--gens g`, `--seuil f`, `--seed s`, `--print-every k`, `--svg dir`, `--html file`.
`--svg` writes one SVG image per generation; `--html` writes a standalone animated page
with all generations. `empty-pct` must be in `[0,100]`; `arrivals`, `gens`, and
`print-every` must be nonnegative.

## Tests

With OCaml ≥ 4.08 and Node.js ≥ 18 installed:

```
ocamlopt schelling.ml -o schelling
node --test tests/demo.test.js tests/cli.test.js
```

The demo suite runs the actual inline JavaScript with mocked browser APIs. The CLI suite
checks the compiled program, including seeded reproducibility, boundary behavior,
population conservation, termination, invalid arguments, and SVG/HTML output. The CI
workflow runs both suites on every push and pull request.

## History

- **2007**: subject « Évolution ségrégative » (fiche synoptique); original interactive
  toplevel scripts — the archived file holds the city setup + satisfaction rule, with no
  simulation loop (the fiche describes the full session's per-iteration updates). Kept out
  of this repository on purpose (simplicity); they only ran on
  the OCaml 3.x/4.0 toplevel of the time anyway.
- **2026**: AI-assisted modernization — `schelling.ml` (changes listed above), this
  README, and the `index.html` demo page; published via GitHub Pages.

## References

From the 2007 fiche synoptique (original project bibliography):

- Jean-Paul Delahaye, *« La ségrégation urbaine : une fatalité ? »*, Pour la Science n° 339, p. 90–95, janvier 2006.
- T. C. Schelling, *Dynamic Models of Segregation*, Journal of Mathematical Sociology 1 (1971), 143–186.
- R. Pancs et N. J. Vriend, *Schelling's spatial proximity model of segregation revisited*, Journal of Public Economics 91 (2007), 1–24.
- A. J. Laurie et N. K. Jaggi, *Role of "Vision" in Neighborhood Racial Segregation: A Variant of the Schelling Segregation Model*.
- J.-P. Nadal et M. B. Gordon, *Physique Statistique de phénomènes collectifs en sciences économiques et sociales*, Mathematical Social Sciences 172 (2005), 65–88.
- Denis Phan, http://perso.univ-rennes1.fr/denis.phan/complexe/schellingfr.html, et Jean-Jacques Helluin, http://perso.orange.fr/jjh/ifu/modelisation/modele_de_schelling.htm (liens cités en 2007, aujourd'hui hors ligne).

Added later:

- T. C. Schelling, *Micromotives and Macrobehavior*, W. W. Norton, 1978 — chapters 1–2.
- W. A. V. Clark, *Residential Preferences and Neighborhood Racial Segregation: A Test of the Significance of Societal Factors*, Demography 28 (1991), 1–24.
