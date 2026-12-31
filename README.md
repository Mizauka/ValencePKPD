# ValencePKPD

Pure-Dart pharmacokinetic (PK), pharmacodynamic (PD), receptor tolerance ODE, Bayesian lab calibration (OU-Kalman & piecewise ratio), drug–drug interaction (DDI), and dosage-tier evaluation engine for **The Valence Project**.

## Features

- **PK Models (`src/pk/`)**: One-compartment, two-compartment, multi-compartment depot ester, bi-exponential, zero-order transdermal patch, Widmark BAC, and tracked-only schedules.
- **PD & Target Occupancy (`src/pd/`)**:
  - Three explicit PD modes (`PdMode.pkOnly`, `PdMode.occupancy`, `PdMode.acuteTolerance`).
  - Receptor / transporter target occupancy (`SERT`, `NET`, `D2`, etc.) with therapeutic window classification and slow clinical onset lag.
  - Two-parameter receptor downregulation ODE (`dR/dt = kRec*(1-R) - kDown*S(t)*R`) with cross-tolerance groups.
  - DDI risk matrix, active/candidate/batch interaction evaluation, and harm-reduction dosage severity tiers.
- **Lab Calibration (`src/calibration.dart`)**: Ornstein–Uhlenbeck Kalman smoother (68% / 95% credible intervals) and piecewise ratio interpolation.
- **Cross-Domain Snapshot Port (`src/pharmacological_snapshot.dart`)**: Immutable `PharmacologicalSnapshot` read-only view at any `epochH` for downstream mood/feelings and plurality/multiplicity correlation modules.
- **Zero runtime dependencies**: Pure Dart, usable in Flutter apps, Dart CLI tools, servers, and Web/WASM.

## Usage

```dart
import 'package:valence_pkpd/valence_pkpd.dart';
```

## License & Attribution

- Licensed under the **GNU General Public License v3.0** — see [`LICENSE`](LICENSE). Versions released before this change remain available under the MIT License.
- Portions of the pharmacokinetic simulation models and calibration logic are derived from [Oyama's HRT Tracker](https://github.com/SmirnovaOyama/Oyama-s-HRT-Tracker) (Copyright (c) 2025 Joseph Smirnova Oyama), licensed under the **MIT License**; see [`NOTICE`](NOTICE) for the full attribution.

