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

## Dataset field semantics (0.3.0-alpha.8)

- **Dose units are strict**: `doseToMg`/`mgToDoseUnit` throw
  `ArgumentError` for unknown units instead of assuming mg. Rate units
  (`µg/h`) need `durationH`; `IU` needs the drug-specific
  `iuPotencyMgPerIu` (dataset: `parameters.iu_potency_mg_per_iu`);
  `mg/day`-style units convert to a daily total, not a single dose.
  `tryDoseToMg`/`tryMgToDoseUnit` return `null` for graceful degradation.
- **`vd_basis`** (`vss`/`vz`/`v1`/`vd_over_f`, drug-level or per-route):
  only `vd_over_f` changes numerics — the stated apparent volume is
  restored to true `Vd = (Vd/F) * F_study` so route `F` is not counted
  twice in `C = F_route * Dose / Vd`. Absent field = legacy behaviour.
- **`estimated_pk`** accepts the legacy blanket `true` or a
  per-parameter map/list (`{"half_life": true}`, `["ka"]`, or top-level
  `estimated_parameters`); query with `DrugRecord.isPkParameterEstimated`.
- **Dosage tiers** are judged on their scope via `evaluateDoseLoad`:
  single amount vs `max_single`/`danger_single`, 24 h cumulative vs
  daily tiers/`max_daily`. Daily-scope EC50 anchors use steady-state
  average concentration (`estimateSubstanceEc50Detailed`).
- **DDI evidence** is whitelisted (`isVerifiedDdiSource`): empty or
  arbitrary sources are unverified-only and never raise active alerts.
  Evaluation retains distinct mechanisms per drug pair
  (`lookupClassInteractions`).

## License & Attribution

- Licensed under the **GNU General Public License v3.0** — see [`LICENSE`](LICENSE). Versions released before this change remain available under the MIT License.
- Portions of the pharmacokinetic simulation models and calibration logic are derived from [Oyama's HRT Tracker](https://github.com/SmirnovaOyama/Oyama-s-HRT-Tracker) (Copyright (c) 2025 Joseph Smirnova Oyama), licensed under the **MIT License**; see [`NOTICE`](NOTICE) for the full attribution.

