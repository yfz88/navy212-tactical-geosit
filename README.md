# Bellhop Acoustic Modeling & Uncertainty Console

**Author:** Felicia Zhang | **Navy-212, CMU Lean Innovation Lab F26 project**

Models ocean sound propagation with **Bellhop**, runs 20 Monte Carlo ocean snapshots, and exports an interactive **GeoSit Tactical Console** (`HTML5`).

**Live Console (Vercel):** https://navy212-tactical-geosit.vercel.app/html/GeoSit_Tactical_Console

---

## How It Works

Physics runs are separated from plotting via [`run_workflow.m`](run_workflow.m), so you can update charts or the web console without re-running Bellhop.

```mermaid
flowchart LR
    A["1. Inputs<br/>Ocean & seafloor files"] --> B["2. Monte Carlo<br/>20 Bellhop runs"]
    B --> C["3. Saved Data<br/>.mat files in Outputs/"]
    C --> D["4. Stats & Cleanup<br/>IQR thresholds + Inf fix"]
    D --> E["5a. PNG Plots<br/>Spread & TL charts"]
    D --> F["5b. Web Console<br/>Standalone HTML5 UI"]
```

---

## Key Files & Folders

* [`run_workflow.m`](run_workflow.m) — Main entry point (full run or display-only rebuild).
* [`pipeline/run_monte_carlo.m`](pipeline/run_monte_carlo.m) — Perturbs the sound speed profile 20 times and runs Bellhop.
* [`pipeline/compute_ensemble_stats.m`](pipeline/compute_ensemble_stats.m) — Cleans shadow-zone `Inf` gaps and computes IQR color thresholds.
* [`pipeline/plot_spread_distribution.m`](pipeline/plot_spread_distribution.m) — Exports the 3-panel uncertainty chart (boxplot, histogram, CDF).
* [`pipeline/plot_SE_and_FOM.m`](pipeline/plot_SE_and_FOM.m) — Exports 2D TL field and 1D FOM cutoff plots.
* [`pipeline/load_mc_results.m`](pipeline/load_mc_results.m) — Loads saved `.mat` files by case number or test name.
* [`html/export_geosit_to_html.m`](html/export_geosit_to_html.m) — Builds HTML consoles from [`html/template_geosit_console.html`](html/template_geosit_console.html).
* [`Inputs/`](Inputs) — Ocean & seafloor inputs (`Test1`, `Test2`, `Test3`, `Test4`).
* [`Outputs/`](Outputs) — Saved results for `Case_1` (`66 ft`), `Case_4` (`197 ft`), and `Case_3` (`328 ft`).
* [`bellhop/`](bellhop) — Bellhop ray-tracing engine.
* [`Other/`](Other) — Archived scripts and legacy plots.

---

## Input Cases

* **`Test1.*` (`Case_1`):** North Atlantic HYCOM profile, `20 m` (`66 ft`) sonar depth, `-50°` to `+20°` angles.
* **`Test4.*` (`Case_4`):** Same environment, `60 m` (`197 ft`) sonar depth, `-50°` to `+50°` angles.
* **`Test3.*` (`Case_3`):** Same environment, `100 m` (`328 ft`) sonar depth, `-50°` to `+50°` angles.
* **`Test2.*`:** Munk canonical profile (reference only).
* **Add a new case (`Test<N>`):** Copy `Inputs/Test1.*` → `Inputs/Test<N>.*`, edit `Test<N>.env`, and run `run_workflow('full', 'Test<N>')`.

---

## Model & Console Details

### Stage 1: Monte Carlo (`run_monte_carlo.m`)
* Runs `20` realizations with `1,500` beams out to `40 km` (`43.7 kyd`) and `300` depth cells.
* Decimates redundant surface mixed-layer points (`Test1` / `Test3` / `Test4`) to speed up runs.
* Applies Mode-1 internal-wave heave ($\Delta z_{\text{max}} \sim \mathcal{N}(0, 8\text{ m})$, $z_{\text{core}} = 200\text{ m}$) plus bulk sound speed shift ($\Delta c \sim \mathcal{N}(0, 0.2\text{ m/s})$).

### Stage 2: Color Scale (`compute_ensemble_stats.m`)
* Interpolates across interior shadow-zone `Inf` points so `mean_TL` stays smooth.
* Sets spread thresholds across all 100 target depths (`33–3,306 ft`):
  * **Low (`Q1`, 25th pct):** Steady signal.
  * **Medium (`Q1`–`Q3`, middle 50%):** Moderate spread.
  * **High (`> Q3`, capped at `p99`):** Unstable spread; Tukey whisker ($Q_3 + 1.5 \cdot \text{IQR}$) flags outliers.

### Stage 3: Web Console (`GeoSit_Tactical_Console.html`)
* **Top Bar:** `FOM` badge, `Grayscale` / `Color` toggle, `? Console Guide` (with shortcuts), `? Terms` glossary, and `Lock Pin`.
* **Left Column:** Polar PPI radar (`kyd`), 3-stop **Sonar Depth** slider (`66`, `197`, `328 ft`), and **Ocean & Model** card (`North Atlantic • BELLHOP`, seafloor range, `Sonar Freq & Surface SSP`, thermocline depth).
* **Right Column:** Full-height 1D **TL** (`Worst Case` & `Mean Cutoff` lines) and **Pd** plots, 100-depth **Target Depth** slider (`33–3,306 ft`), and **Range Inspector**.

---

## Quick Usage

### 1. Rebuild Plots & Console (~5 sec, no Bellhop rerun)
```matlab
run_workflow                                                    % Newest case
run_workflow('display', 'Outputs/Case_1/MonteCarlo_Results.mat') % Explicit Case 1
run_workflow('display', 4)                                       % Case 4 + unified console
run_workflow('all_displays')                                    % Also rebuild SE/FOM PNGs
```

### 2. Full Simulation Run
```matlab
run_workflow('full', 'Test1')             % Run Bellhop MC -> Outputs/Case_1/
run_workflow('full', 'Test4', 20, 1500)   % Run Bellhop MC -> Outputs/Case_4/
```

### 3. Open the Console
* **Live:** https://navy212-tactical-geosit.vercel.app/html/GeoSit_Tactical_Console
* **Offline:** Double-click [`index.html`](index.html), [`html/GeoSit_Tactical_Console.html`](html/GeoSit_Tactical_Console.html), or any `Outputs/Case_<N>/GeoSit_Tactical_Console_*.html`.

---

## Vercel Setup

```mermaid
flowchart LR
    A["Push to main<br/>(or vercel --prod)"] --> B["Vercel Static Host<br/>vercel.json rewrites"]
    B --> C["html/GeoSit_Tactical_Console.html<br/>(all data embedded)"]
```

* [`vercel.json`](vercel.json) sets `cleanUrls: true` and routes `/`, `/console`, and `/html/GeoSit_Tactical_Console` → [`html/GeoSit_Tactical_Console.html`](html/GeoSit_Tactical_Console.html).
* [`index.html`](index.html) handles local folder redirects.
* No build step or backend is needed.

---

## Key Outputs

* [`html/GeoSit_Tactical_Console.html`](html/GeoSit_Tactical_Console.html) — Unified HTML5 console comparing `66 ft`, `197 ft`, and `328 ft` sonar depths.
* `Outputs/Case_<N>/MonteCarlo_Results*.mat` — Saved ocean profiles, grids, sonar settings, and ensemble TL.
* `Outputs/Case_<N>/Test_MC_*.shd.mat` — Bellhop complex pressure fields for each of the 20 runs.
* `Outputs/Case_<N>/TL_Spread_Distribution*.png` — 3-panel uncertainty chart (boxplot, histogram, CDF).
* `Outputs/Case_<N>/GeoSit_Tactical_Console_*.html` — Single-case HTML5 console for that sonar depth.
* `Outputs/Case_<N>/Transmission_Loss_2D_Field*.png` & `Transmission_Loss_Curves*.png` — 2D TL field and 1D FOM cutoff curves (`run_workflow('all_displays')`).
