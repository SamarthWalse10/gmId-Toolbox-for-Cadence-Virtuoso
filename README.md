# gm/Id Toolbox for Cadence Virtuoso

Characterize the NMOS and PMOS devices of your PDK for gm/Id-based analog design,
entirely inside Cadence Virtuoso. The Toolbox draws a small diode-connected test
bench, runs Spectre directly (no ADE setup needed), checks every operating point
and plots the design charts in ViVA: gm/Id, gm/gds, gm/cgg (fT), Id/W, gm/W,
gds/Id and Vov against each other, for any set of widths and lengths.

Version 2.0.0 (December 2026), the first public release.

![The Characterization window](docs/images/characterization.png)

## Features

- **One window for a whole characterization**: device library and cells, bias,
  the widths and lengths to simulate, the drain-current sweep and the process
  corner. Validate checks everything before anything is built.
- **Runs in the background**: the W/L are simulated one after another while
  Virtuoso stays usable, with a progress bar. A run can be extended later with
  more W/L.
- **Any PDK**: four-terminal MOS cells of any PDK. Model files and corners are
  found automatically from the PDK's own settings.
- **Every operating point checked**: the bias current, Vds = Vgs, the body bias
  and the signs of gm, gds and cgg; a NOTE marks where |Vgs| passes VDD or the
  channel current falls short at high bias.
- **Plot dashboard**: choose a run, NMOS, PMOS or both side by side, the X and Y
  quantities and the lengths; every change redraws the ViVA graph.
- **CSV export** for MATLAB or Python, one row per sweep point.
- **Kept between sessions**: every field of the windows, every run on disk.
- **User guide inside Virtuoso**: every field, button and message explained.

## Requirements

- A Linux machine with Cadence Virtuoso and Spectre. Developed and tested on
  Virtuoso IC25.1 with Spectre 25.1; older releases are untested.
- `which spectre`, typed in the shell that starts Virtuoso, prints a path (or you
  type Spectre's path in the window's Advanced options).
- A PDK whose MOS devices you may simulate.
- Nothing to compile or install: the Toolbox is plain SKILL.

## Installation

### 1. Download

On the Linux machine where you run Virtuoso, in a folder you can write to (here
`~/cadence_designs`):

```sh
mkdir -p ~/cadence_designs && cd ~/cadence_designs
git clone https://github.com/SamarthWalse10/gmId-Toolbox-for-Cadence-Virtuoso.git gmId_toolbox
cd gmId_toolbox && pwd        # the folder's absolute path, needed below
```

The last word of the `git clone` line names the folder `gmId_toolbox`.

Without git: on this page, **Code > Download ZIP**. Unzip it on that machine and
rename the folder `gmId-Toolbox-for-Cadence-Virtuoso-main` to `gmId_toolbox`.

Below, `/home/<you>/cadence_designs/gmId_toolbox` stands for the folder's
absolute path.

### 2. Load it in Virtuoso (one session)

In the CIW (the Command Interpreter Window that opens with Virtuoso), type, with
your own path:

```skill
load("/home/<you>/cadence_designs/gmId_toolbox/scripts/gmIdToolbox.il")
```

The CIW shows

```
gm/Id Toolbox 2.0.0 READY. Folder /home/<you>/cadence_designs/gmId_toolbox (runs/, settings.txt, load.log).
gm/Id Toolbox: windows and user guide in the CIW menu gm/Id Toolbox; the guide also opens with each window's Help button or gmIdHelp().
gm/Id Toolbox: Spectre found: <the spectre that will run>
```

The menu **gm/Id Toolbox** appears in the CIW and the Characterization window
opens.

![The gm/Id Toolbox menu and the load messages in the CIW](docs/images/ciw_menu.png)

### 3. Load it at every start (`.cdsinit`)

Add this line to your `.cdsinit` (usually in the folder you start Virtuoso from,
or in your home folder; make the file if there is none):

```skill
loadi("/home/<you>/cadence_designs/gmId_toolbox/scripts/gmIdToolbox.il")
```

`loadi()` is `load()` that, when an error happens while the file loads, prints it
in the CIW and carries on, so the lines after it in `.cdsinit` still run. To get
only the menu at start-up, and open the window yourself later, put this line
before it:

```skill
gmIdToolboxNoWindow = t
```

## First run

1. Open **gm/Id Toolbox > Characterization...** (already open after loading).
2. Choose the **Device library**, then the **NMOS cell** and the **PMOS cell**.
   Set **VDD** to your devices' supply.
3. To start small, keep one width and one or two lengths, for example
   **Widths (m)** `5u` and **Lengths (m)** `0.28u 0.34u`.
4. Press **Validate**. The status area at the bottom shows a green OK and what
   will run; nothing is created yet.
5. Press **Build and run**. The progress bar fills up while Spectre runs.

![A run in progress](docs/images/characterization_running.png)

The bench schematics go to the **Bench library** (default
`gmId_characterization`); if it does not exist, Build and run creates it in the
folder Virtuoso was started from. The results go to the `runs/` folder of the
Toolbox unless you choose another **Results folder**.

## Plotting the results

When a run ends, the plot dashboard opens and draws gm/gds versus gm/Id in ViVA,
PMOS on the left and NMOS on the right. Choose another run, NMOS, PMOS or both,
the X and Y quantities (gm/Id, gm/gds, gm/cgg, Id/W, gm/W, gds/Id, Vov, Vgs, Vth,
Vdsat) and the lengths: every change redraws the graph. **Export CSV** writes
`nmos_LUT.csv` and `pmos_LUT.csv` (one row per sweep point) for MATLAB or Python.

![The plot dashboard](docs/images/plot_dashboard.png)

![A ViVA graph drawn by the Toolbox](docs/images/viva_graph.png)

*gm/gds versus Vov, PMOS on the left and NMOS on the right. The axis values are
hidden because they come from the foundry's device models.*

## User guide

Every field, button and message is explained in the user guide: **gm/Id Toolbox >
User guide...**, the **Help** button of each window, or `gmIdHelp()` in the CIW.
It is also the plain-text file [scripts/USER_GUIDE.txt](scripts/USER_GUIDE.txt).

![The user guide window](docs/images/user_guide.png)

## What is in the repository

```
gmId_toolbox/
  README.md              this page
  .gitignore             keeps your runs, settings and reference values out of git
  .gitattributes         keeps Linux line endings in every copy
  scripts/               the Toolbox; the only folder Virtuoso loads
    gmIdToolbox.il       the loader: the only file you load
    gmIdSupport.il       shared support: folders, typed numbers, window settings
    gmIdModels.il        model files and process corners
    gmIdDevices.il       device sizing and the bench schematic
    gmIdEngine.il        Spectre runs, results, checks, CSV, CIW commands
    gmIdWindows.il       the three windows and the CIW menu
    USER_GUIDE.txt       the user guide (also shown inside Virtuoso)
  docs/images/           the pictures on this page
```

The Toolbox writes its own files next to `scripts/`. They are yours, and
`.gitignore` keeps them out of git:

```
  runs/                    your runs, one folder each (results, decks, logs, CSV)
  settings.txt             the fields of the windows, kept between sessions
  load.log                 what the files printed while loading
  device_report_<lib>.txt  written by gmIdDeviceReport()
  golden_values.txt        optional reference values you write (guide, section 9)
```

## Updating

```sh
cd ~/cadence_designs/gmId_toolbox
git pull
```

(or download the ZIP again and copy its `scripts/` folder over yours), then
restart Virtuoso or load `gmIdToolbox.il` again. Your runs, settings and
reference values are not touched.

## Removing

Delete the `loadi(...)` line from `.cdsinit` and delete the `gmId_toolbox` folder
(your runs are in its `runs/` folder). The bench cells stay in the bench library
until you delete them.

## Reference values (golden checks)

The Toolbox can compare each finished W/L with operating-point values you trust,
for example from an ADE simulation of the same device at the same bias. Such
numbers come from your PDK's models, so none are included here: write your own
in `golden_values.txt` in the Toolbox folder (format in the user guide,
section 9). Without that file there is simply no golden check.

## Tested with

Simulated in Virtuoso IC25.1 with Spectre 25.1 at the typical, slow and fast
corners (tt, ss and ff, or the PDK's own names for them): 12 NMOS/PMOS pairs in
five PDKs, 36 runs.

| PDK | Process | NMOS / PMOS cells |
| --- | --- | --- |
| gpdk045 | Cadence generic 45 nm | nmos1v / pmos1v, nmos2v / pmos2v |
| gpdk180 | Cadence generic 180 nm | nmos / pmos, nmoshv / pmoshv |
| tsmc18 | TSMC 180 nm | nmos2v / pmos2v, rfnmos2v / rfpmos2v |
| tsmcN28 | TSMC 28 nm | nch_dnw_mac / pch_mac, nch_18_dnw_mac / pch_18_mac, nmos_rf_nw / pmos_rf_nw |
| tsmcN65 | TSMC 65 nm | nch / pch, nch_25 / pch_25, nmos_rf / pmos_rf |

RF cells take only the sizes their model's bins cover; a W/L outside them is
reported in the CIW and the run goes on with the others. For another PDK, check
your first run; `gmIdDeviceReport()` in the CIW shows what the Toolbox sees in a
cell.

## Questions and problems

Open an issue on the
[Issues page](https://github.com/SamarthWalse10/gmId-Toolbox-for-Cadence-Virtuoso/issues)
with the CIW lines, `load.log` (if loading failed) or the W/L's `gmId_detail.log`
and `psf/spectre.out`, and for a device problem the file `gmIdDeviceReport()`
writes. Leave out anything your PDK licence does not let you share, such as
model files or model parameters.

## Author

Samarth Walse ([SamarthWalse10](https://github.com/SamarthWalse10))

## License

Copyright (c) 2026 Samarth Walse. All rights reserved.

No license is granted; contact the author for permission to use, copy or modify
the code.

## Acknowledgements

- The gm/Id design method that the Toolbox automates:
  F. Silveira, D. Flandre and P. G. A. Jespers, "A gm/ID based methodology for
  the design of CMOS analog circuits and its application to the synthesis of a
  silicon-on-insulator micropower OTA," *IEEE Journal of Solid-State Circuits*,
  vol. 31, no. 9, pp. 1314-1319, Sep. 1996; and P. G. A. Jespers and B. Murmann,
  *Systematic Design of Analog CMOS Circuits: Using Pre-Computed Lookup Tables*,
  Cambridge University Press, 2017.
- [Claude](https://claude.ai), the AI assistant by Anthropic, which helped write,
  check and document the Toolbox's SKILL code.
