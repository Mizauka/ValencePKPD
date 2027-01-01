import 'dart:math' as math;
import 'dart:typed_data';

import 'types.dart';
import 'units.dart';

double? interpolateConcentration(
  List<double> timeH,
  List<double> conc,
  double target,
) {
  final n = timeH.length;
  if (n == 0 || conc.length != n) return null;
  if (target < timeH.first || target > timeH.last) return 0.0;
  if (target == timeH.first) return conc.first;
  if (target == timeH.last) return conc.last;

  var low = 0;
  var high = n - 1;
  while (high - low > 1) {
    final mid = (low + high) >> 1;
    final tm = timeH[mid];
    if ((tm - target).abs() < 1e-9) return conc[mid];
    if (tm < target) {
      low = mid;
    } else {
      high = mid;
    }
  }

  final t0 = timeH[low];
  final t1 = timeH[high];
  if ((t1 - t0).abs() < 1e-12) return conc[low];
  final frac = (target - t0) / (t1 - t0);
  return conc[low] + (conc[high] - conc[low]) * frac;
}

const double _minSimConc = 1e-6;
const double _minRatio = 0.1;
const double _maxRatio = 10.0;

List<(double, double)> buildRatioInterpolator(
  List<double> simTimeH,
  List<double> simConc,
  List<LabResult> labs,
  String simUnit,
  double molecularWeight,
) {
  if (simTimeH.isEmpty || labs.isEmpty) return const [];

  final points = <(double, double)>[];
  for (final lab in labs) {
    final obs = tryConvertConcentration(
      lab.concValue,
      lab.unit,
      simUnit,
      molecularWeight,
    );
    if (obs == null || !obs.isFinite || obs <= 0) continue;
    final pred = interpolateConcentration(simTimeH, simConc, lab.timeH);
    if (pred == null || pred < _minSimConc) continue;
    final ratio = (obs / pred).clamp(_minRatio, _maxRatio);
    points.add((lab.timeH, ratio));
  }

  points.sort((a, b) => a.$1.compareTo(b.$1));
  return points;
}

double evalRatioInterpolator(List<(double, double)> points, double timeH) {
  final len = points.length;
  if (len == 0) return 1.0;
  if (len == 1) return points[0].$2;
  if (timeH <= points.first.$1) return points.first.$2;
  if (timeH >= points.last.$1) return points.last.$2;

  var low = 0;
  var high = len - 1;
  while (high - low > 1) {
    final mid = (low + high) >> 1;
    if ((points[mid].$1 - timeH).abs() < 1e-9) return points[mid].$2;
    if (points[mid].$1 < timeH) {
      low = mid;
    } else {
      high = mid;
    }
  }

  final left = points[low];
  final right = points[high];
  final dt = right.$1 - left.$1;
  if (dt.abs() < 1e-12) return left.$2;
  final frac = (timeH - left.$1) / dt;
  return (left.$2 + (right.$2 - left.$2) * frac).clamp(_minRatio, _maxRatio);
}

class OUKalmanParams {
  const OUKalmanParams({
    required this.tau,
    required this.theta,
    required this.sigma,
    required this.mu,
    this.sigmaB = 0.35,
  });

  final double tau;
  final double theta;
  final double sigma;
  final double mu;

  /// Prior standard deviation of the persistent individual random effect `b_i`
  /// on log-concentration scale in `x(t) = b_i + eps(t)`.
  ///
  /// Setting [sigmaB] to `0.0` degenerates the two-component smoother to the
  /// classic single-state zero-mean Ornstein-Uhlenbeck smoother.
  final double sigmaB;
}

final OUKalmanParams kDefaultOUKalmanParams = OUKalmanParams(
  tau: 0.198,
  theta: math.ln2 / (7.0 * 24.0),
  sigma: 0.02,
  mu: 0.0,
  sigmaB: 0.35,
);

class OUKalmanResult {
  const OUKalmanResult({
    required this.m,
    required this.p,
    required this.usedObsCount,
    this.persistentMean,
    this.persistentVar,
    this.driftMean,
    this.driftVar,
  });

  final Float64List m;
  final Float64List p;
  final int usedObsCount;
  final Float64List? persistentMean;
  final Float64List? persistentVar;
  final Float64List? driftMean;
  final Float64List? driftVar;
}

/// Two-component 2x2 Kalman filter + Rauch-Tung-Striebel smoother on log-ratio
/// space `x(t) = b_i + eps(t)`, combining a time-invariant individual random
/// effect `b_i ~ N(mu, sigmaB^2)` with a stationary Ornstein-Uhlenbeck drift
/// `eps(t)` (reversion rate `theta`, diffusion `sigma`).
///
/// Supports arbitrary non-uniform step intervals `dt_k = t_k - t_{k-1}`.
OUKalmanResult buildOUKalman(
  List<double> simTimeH,
  List<double> simConc,
  List<LabResult> labs,
  String simUnit,
  double molecularWeight, {
  OUKalmanParams? params,
}) {
  final pConfig = params ?? kDefaultOUKalmanParams;
  final n = simTimeH.length;
  if (n == 0) {
    return OUKalmanResult(
      m: Float64List(0),
      p: Float64List(0),
      usedObsCount: 0,
      persistentMean: Float64List(0),
      persistentVar: Float64List(0),
      driftMean: Float64List(0),
      driftVar: Float64List(0),
    );
  }

  final tau2 = math.max(1e-12, pConfig.tau * pConfig.tau);
  final pInf = pConfig.theta > 0
      ? (pConfig.sigma * pConfig.sigma) / (2.0 * pConfig.theta)
      : 0.0;
  final sigmaB = pConfig.sigmaB > 0 ? pConfig.sigmaB : 0.0;
  final pB0 = sigmaB * sigmaB;
  final tMin = simTimeH.first;
  final tMax = simTimeH.last;

  final labObs = <(double, double)>[];
  for (final lab in labs) {
    if (lab.timeH < tMin || lab.timeH > tMax) continue;
    final obs = tryConvertConcentration(
      lab.concValue,
      lab.unit,
      simUnit,
      molecularWeight,
    );
    if (obs == null || !obs.isFinite || obs <= 0) continue;
    final pred = interpolateConcentration(simTimeH, simConc, lab.timeH);
    if (pred == null || pred < _minSimConc) continue;
    final z = math.log(obs) - math.log(pred);
    if (!z.isFinite || z.abs() > 3.5) continue;
    labObs.add((lab.timeH, z));
  }
  labObs.sort((a, b) => a.$1.compareTo(b.$1));

  if (labObs.isEmpty) {
    final totalVar = math.max(1e-9, pB0 + pInf);
    return OUKalmanResult(
      m: Float64List(n)..fillRange(0, n, pConfig.mu),
      p: Float64List(n)..fillRange(0, n, totalVar),
      usedObsCount: 0,
      persistentMean: Float64List(n)..fillRange(0, n, pConfig.mu),
      persistentVar: Float64List(n)..fillRange(0, n, pB0),
      driftMean: Float64List(n),
      driftVar: Float64List(n)..fillRange(0, n, pInf),
    );
  }

  final grid = <double>[];
  final simToGridIdx = Int32List(n);
  var si = 0;
  var li = 0;
  while (si < n || li < labObs.length) {
    final ts = si < n ? simTimeH[si] : double.infinity;
    final tl = li < labObs.length ? labObs[li].$1 : double.infinity;
    if (ts <= tl) {
      if (grid.isEmpty || (grid.last - ts).abs() > 1e-12) {
        grid.add(ts);
      }
      simToGridIdx[si] = grid.length - 1;
      si++;
    } else {
      if (grid.isEmpty || (grid.last - tl).abs() > 1e-12) {
        grid.add(tl);
      }
      li++;
    }
  }

  final gridN = grid.length;
  final mbFwd = Float64List(gridN);
  final meFwd = Float64List(gridN);
  final p00Fwd = Float64List(gridN);
  final p01Fwd = Float64List(gridN);
  final p11Fwd = Float64List(gridN);

  final mbPred = Float64List(gridN);
  final mePred = Float64List(gridN);
  final p00Pred = Float64List(gridN);
  final p01Pred = Float64List(gridN);
  final p11Pred = Float64List(gridN);

  var mb = pConfig.mu;
  var me = 0.0;
  var p00 = pB0;
  var p01 = 0.0;
  var p11 = pInf;
  var labPtr = 0;

  for (var i = 0; i < gridN; i++) {
    if (i > 0) {
      final dt = grid[i] - grid[i - 1];
      if (dt > 0) {
        final phi = pConfig.theta > 0 ? math.exp(-pConfig.theta * dt) : 1.0;
        final q = pInf * (1.0 - phi * phi);
        me = phi * me;
        p01 = phi * p01;
        p11 = phi * phi * p11 + q;
      }
    }

    mbPred[i] = mb;
    mePred[i] = me;
    p00Pred[i] = p00;
    p01Pred[i] = p01;
    p11Pred[i] = p11;

    while (labPtr < labObs.length &&
        (labObs[labPtr].$1 - grid[i]).abs() < 1e-9) {
      final innov = labObs[labPtr].$2 - (mb + me);
      final s = p00 + 2.0 * p01 + p11 + tau2;
      if (s > 1e-18) {
        final k0 = (p00 + p01) / s;
        final k1 = (p01 + p11) / s;
        mb += k0 * innov;
        me += k1 * innov;

        // Joseph-form covariance update preserves symmetry and PSD.
        final a00 = 1.0 - k0;
        final a01 = -k0;
        final a10 = -k1;
        final a11 = 1.0 - k1;

        final r00 = a00 * p00 + a01 * p01;
        final r01 = a00 * p01 + a01 * p11;
        final r10 = a10 * p00 + a11 * p01;
        final r11 = a10 * p01 + a11 * p11;

        p00 = math.max(0.0, r00 * a00 + r01 * a01 + tau2 * k0 * k0);
        p01 = r00 * a10 + r01 * a11 + tau2 * k0 * k1;
        p11 = math.max(0.0, r10 * a10 + r11 * a11 + tau2 * k1 * k1);
        final maxOff = math.sqrt(p00 * p11);
        if (p01.abs() > maxOff) {
          p01 = p01.sign * maxOff;
        }
      }
      labPtr++;
    }

    mbFwd[i] = mb;
    meFwd[i] = me;
    p00Fwd[i] = p00;
    p01Fwd[i] = p01;
    p11Fwd[i] = p11;
  }

  final mbSmooth = Float64List.fromList(mbFwd);
  final meSmooth = Float64List.fromList(meFwd);
  final p00Smooth = Float64List.fromList(p00Fwd);
  final p01Smooth = Float64List.fromList(p01Fwd);
  final p11Smooth = Float64List.fromList(p11Fwd);

  for (var i = gridN - 2; i >= 0; i--) {
    final dt = grid[i + 1] - grid[i];
    if (dt <= 0) {
      mbSmooth[i] = mbSmooth[i + 1];
      meSmooth[i] = meSmooth[i + 1];
      p00Smooth[i] = p00Smooth[i + 1];
      p01Smooth[i] = p01Smooth[i + 1];
      p11Smooth[i] = p11Smooth[i + 1];
      continue;
    }

    final phi = pConfig.theta > 0 ? math.exp(-pConfig.theta * dt) : 1.0;
    final q = pInf * (1.0 - phi * phi);

    final f00 = p00Fwd[i];
    final f01 = p01Fwd[i];
    final f11 = p11Fwd[i];

    final dMb = mbSmooth[i + 1] - mbPred[i + 1];
    final dMe = meSmooth[i + 1] - mePred[i + 1];
    final d00 = p00Smooth[i + 1] - p00Pred[i + 1];
    final d01 = p01Smooth[i + 1] - p01Pred[i + 1];
    final d11 = p11Smooth[i + 1] - p11Pred[i + 1];

    if (f00 > 1e-18) {
      // Exact closed-form 2x2 RTS gain exploiting F = diag(1, phi):
      // Row 0 of G is identically [1, 0] because b_{i+1} = b_i.
      final det0 = math.max(0.0, f00 * f11 - f01 * f01);
      final detPred = phi * phi * det0 + f00 * q;
      final double g10;
      final double g11;
      if (detPred > 1e-18) {
        g10 = (q * f01) / detPred;
        g11 = (phi * det0) / detPred;
      } else {
        g10 = 0.0;
        g11 = 1.0;
      }

      mbSmooth[i] = mbFwd[i] + dMb;
      meSmooth[i] = meFwd[i] + g10 * dMb + g11 * dMe;

      final gp10 = g10 * d00 + g11 * d01;
      final gp11 = g10 * d01 + g11 * d11;

      var s00 = math.max(0.0, f00 + d00);
      var s01 = f01 + d00 * g10 + d01 * g11;
      var s11 = math.max(0.0, f11 + gp10 * g10 + gp11 * g11);
      final maxOff = math.sqrt(s00 * s11);
      if (s01.abs() > maxOff) {
        s01 = s01.sign * maxOff;
      }
      p00Smooth[i] = s00;
      p01Smooth[i] = s01;
      p11Smooth[i] = s11;
    } else {
      // Degenerate single-component OU limit (sigmaB == 0).
      final predVar = p11Pred[i + 1];
      final g11 = predVar > 1e-12 ? (f11 * phi) / predVar : 0.0;
      mbSmooth[i] = mbFwd[i];
      meSmooth[i] = meFwd[i] + g11 * dMe;
      p00Smooth[i] = 0.0;
      p01Smooth[i] = 0.0;
      p11Smooth[i] = math.max(1e-9, f11 + g11 * g11 * d11);
    }
  }

  final outM = Float64List(n);
  final outP = Float64List(n);
  final outBM = Float64List(n);
  final outBV = Float64List(n);
  final outEM = Float64List(n);
  final outEV = Float64List(n);
  for (var i = 0; i < n; i++) {
    final gIdx = simToGridIdx[i];
    final bm = mbSmooth[gIdx];
    final em = meSmooth[gIdx];
    final bv = p00Smooth[gIdx];
    final cov = p01Smooth[gIdx];
    final ev = p11Smooth[gIdx];
    outM[i] = bm + em;
    outP[i] = math.max(1e-9, bv + 2.0 * cov + ev);
    outBM[i] = bm;
    outBV[i] = bv;
    outEM[i] = em;
    outEV[i] = ev;
  }

  return OUKalmanResult(
    m: outM,
    p: outP,
    usedObsCount: labObs.length,
    persistentMean: outBM,
    persistentVar: outBV,
    driftMean: outEM,
    driftVar: outEV,
  );
}

CalibrationBand? generateCalibrationBand(
  CalibrationModelType model,
  List<double> simTimeH,
  List<double> simConc,
  List<LabResult> labs,
  String simUnit,
  double molecularWeight, {
  OUKalmanParams? ouParams,
}) {
  final n = simTimeH.length;
  if (n == 0 || labs.isEmpty) return null;

  if (model == CalibrationModelType.ouKalman) {
    final res = buildOUKalman(
      simTimeH,
      simConc,
      labs,
      simUnit,
      molecularWeight,
      params: ouParams,
    );
    if (res.usedObsCount == 0) return null;

    final calibrated = List<double>.filled(n, 0.0);
    final ci95Low = List<double>.filled(n, 0.0);
    final ci95High = List<double>.filled(n, 0.0);
    final ci68Low = List<double>.filled(n, 0.0);
    final ci68High = List<double>.filled(n, 0.0);

    for (var i = 0; i < n; i++) {
      final c0 = simConc[i];
      if (c0 <= 0) continue;
      final m = res.m[i];
      final p = res.p[i];
      final std = math.sqrt(math.max(0.0, p));

      // Posterior median exp(m) matches the geometric center of the log-normal
      // credible intervals and avoids the +0.5*p Jensen mean bias.
      calibrated[i] = c0 * math.exp(m);
      ci95Low[i] = c0 * math.exp(m - 1.96 * std);
      ci95High[i] = c0 * math.exp(m + 1.96 * std);
      ci68Low[i] = c0 * math.exp(m - std);
      ci68High[i] = c0 * math.exp(m + std);
    }

    return CalibrationBand(
      calibrated: calibrated,
      ci95Low: ci95Low,
      ci95High: ci95High,
      ci68Low: ci68Low,
      ci68High: ci68High,
    );
  }

  final points = buildRatioInterpolator(
    simTimeH,
    simConc,
    labs,
    simUnit,
    molecularWeight,
  );
  if (points.isEmpty) return null;

  final calibrated = List<double>.generate(n, (i) {
    final c0 = simConc[i];
    return c0 > 0
        ? math.max(0.0, c0 * evalRatioInterpolator(points, simTimeH[i]))
        : 0.0;
  });

  return CalibrationBand(
    calibrated: calibrated,
    ci95Low: List<double>.from(calibrated),
    ci95High: List<double>.from(calibrated),
    ci68Low: List<double>.from(calibrated),
    ci68High: List<double>.from(calibrated),
    hasUncertaintyBand: false,
  );
}

/// Default physiological lower bound on calibrated/population concentration
/// ratio when feeding calibrated PK into downstream PD and tolerance models.
const double kDefaultCalibratedPdMinRatio = 0.25;

/// Default physiological upper bound on calibrated/population concentration
/// ratio when feeding calibrated PK into downstream PD and tolerance models.
const double kDefaultCalibratedPdMaxRatio = 4.0;

/// Produces a calibrated [SimulationOutput] suitable for downstream PD
/// occupancy and tolerance integration, clamping the effective multiplier
/// `band.calibrated[i] / sim.concentrations[i]` to `[minRatio, maxRatio]` so
/// outlier lab entries cannot destabilize receptor or tolerance dynamics.
SimulationOutput applyCalibrationToSimulationOutput(
  SimulationOutput sim,
  CalibrationBand? band, {
  double minRatio = kDefaultCalibratedPdMinRatio,
  double maxRatio = kDefaultCalibratedPdMaxRatio,
}) {
  if (band == null || band.calibrated.length != sim.concentrations.length) {
    return sim;
  }
  final lo = minRatio > 0 && minRatio.isFinite ? minRatio : _minRatio;
  final hi = maxRatio >= lo && maxRatio.isFinite ? maxRatio : lo;
  final n = sim.concentrations.length;
  final out = List<double>.filled(n, 0.0);
  for (var i = 0; i < n; i++) {
    final base = sim.concentrations[i];
    if (!base.isFinite || base <= 0) {
      out[i] = 0.0;
      continue;
    }
    final cal = band.calibrated[i];
    if (!cal.isFinite || cal <= 0) {
      out[i] = base * lo;
      continue;
    }
    final ratio = (cal / base).clamp(lo, hi);
    out[i] = base * ratio;
  }
  // Scale the metabolite component by the same per-point ratio applied to
  // the total so the component/total relationship stays consistent.
  final met = sim.metaboliteConcentrations;
  final scaledMet = (met != null && met.length == n)
      ? List<double>.generate(n, (i) {
          final base = sim.concentrations[i];
          if (!base.isFinite || base <= 0 || !met[i].isFinite) return 0.0;
          return met[i] * (out[i] / base);
        })
      : null;
  final eff = sim.effectConcentrations;
  final scaledEff = (eff != null && eff.length == n)
      ? List<double>.generate(n, (i) {
          final base = sim.concentrations[i];
          if (!base.isFinite || base <= 0 || !eff[i].isFinite) return 0.0;
          return eff[i] * (out[i] / base);
        })
      : null;
  return SimulationOutput(
    timeH: sim.timeH,
    concentrations: out,
    drugName: sim.drugName,
    zhName: sim.zhName,
    groupId: sim.groupId,
    displayUnit: sim.displayUnit,
    molecularWeight: sim.molecularWeight,
    metaboliteConcentrations: scaledMet,
    effectConcentrations: scaledEff,
    activeMetaboliteName: sim.activeMetaboliteName,
    betaTargetUnreachable: sim.betaTargetUnreachable,
    betaTargetNearSingular: sim.betaTargetNearSingular,
    halfLifeApparent: sim.halfLifeApparent,
  );
}

/// Batch-applies [bandsByGroupId] (keyed by `groupId` or `drugName`) across
/// [sims] with physiological ratio clamping for PD/tolerance feedback.
List<SimulationOutput> applyCalibrationsToSimulationOutputs(
  List<SimulationOutput> sims,
  Map<String, CalibrationBand> bandsByGroupId, {
  double minRatio = kDefaultCalibratedPdMinRatio,
  double maxRatio = kDefaultCalibratedPdMaxRatio,
}) {
  if (sims.isEmpty || bandsByGroupId.isEmpty) return sims;
  return [
    for (final sim in sims)
      applyCalibrationToSimulationOutput(
        sim,
        bandsByGroupId[sim.groupId] ?? bandsByGroupId[sim.drugName],
        minRatio: minRatio,
        maxRatio: maxRatio,
      ),
  ];
}

/// Population log-normal priors and bounds for individual `(CL_i, F_i/V_i)`
/// Maximum A Posteriori (MAP) Bayesian estimation.
class IndividualPkMapParams {
  const IndividualPkMapParams({
    this.omegaCl = 0.35,
    this.omegaFv = 0.35,
    this.sigmaObs = 0.198,
    this.minEtaCl = -1.5,
    this.maxEtaCl = 1.5,
  });

  final double omegaCl;
  final double omegaFv;
  final double sigmaObs;
  final double minEtaCl;
  final double maxEtaCl;
}

const IndividualPkMapParams kDefaultIndividualPkMapParams =
    IndividualPkMapParams();

/// Posterior MAP estimate of individual clearance (`clMultiplier = exp(etaCl)`)
/// and bioavailability/volume scale (`fvMultiplier = exp(etaFv)`).
class IndividualPkMapEstimate {
  const IndividualPkMapEstimate({
    required this.clMultiplier,
    required this.fvMultiplier,
    required this.etaCl,
    required this.etaFv,
    required this.usedObsCount,
    required this.objectiveValue,
    this.calibratedOutput,
    this.betaTargetUnreachable = false,
    this.betaTargetNearSingular = false,
    this.halfLifeApparent = false,
  });

  final double clMultiplier;
  final double fvMultiplier;
  final double etaCl;
  final double etaFv;
  final int usedObsCount;
  final double objectiveValue;
  final SimulationOutput? calibratedOutput;

  /// Diagnostic: true when the fitted simulation degraded a two-compartment
  /// model to one compartment (`k21 <= betaTarget`). MAP clearance scaling is
  /// homogeneous in the disposition rates, so this can only reflect a
  /// baseline parameter set that was already unreachable, never a degradation
  /// manufactured by the MAP search itself.
  final bool betaTargetUnreachable;

  /// Diagnostic: true when the fitted simulation's two-compartment
  /// kernel sat in the near-singular `k21`/`betaTarget` regime and its
  /// derived `k10` was clamped (see
  /// `TwoCompartmentParams.betaTargetNearSingular`).
  final bool betaTargetNearSingular;

  /// Diagnostic: true when a contributing dose used an apparent
  /// (flip-flop / release-limited) half-life. That value was excluded from
  /// clearance calibration — MAP scaling never moved it — so
  /// [clMultiplier] is identified only by any explicit systemic rates and
  /// otherwise shrinks to its prior; it must not be read as clearance
  /// estimated from the terminal slope.
  final bool halfLifeApparent;
}

/// Solves the 2-parameter log-normal MAP objective over `(etaCl, etaFv)` by
/// exploiting the closed-form optimal `etaFv*(etaCl)` for linear PK scaling and
/// performing a coarse bracket scan + golden-section search over `etaCl`.
///
/// [predictConc] returns the population-scaled predicted concentration at
/// `timeH` when elimination clearance is multiplied by `clMultiplier`.
IndividualPkMapEstimate? fitIndividualPkMap({
  required List<(double timeH, double obsConc)> observations,
  required double? Function(double clMultiplier, double timeH) predictConc,
  IndividualPkMapParams params = kDefaultIndividualPkMapParams,
}) {
  final validObs = <(double, double)>[
    for (final o in observations)
      if (o.$1.isFinite && o.$2.isFinite && o.$2 > 0) o,
  ];
  if (validObs.isEmpty) return null;

  final invSigma2 = 1.0 / math.max(1e-8, params.sigmaObs * params.sigmaObs);
  final invOmegaCl2 = 1.0 / math.max(1e-8, params.omegaCl * params.omegaCl);
  final invOmegaFv2 = 1.0 / math.max(1e-8, params.omegaFv * params.omegaFv);

  ({double obj, double etaFv, int used}) evalAt(double etaCl) {
    final clMult = math.exp(etaCl);
    var sumResid = 0.0;
    final resids = <double>[];
    for (final obs in validObs) {
      final pred = predictConc(clMult, obs.$1);
      if (pred == null || !pred.isFinite || pred < _minSimConc) continue;
      final r = math.log(obs.$2) - math.log(pred);
      if (!r.isFinite || r.abs() > 4.5) continue;
      resids.add(r);
      sumResid += r;
    }
    final m = resids.length;
    if (m == 0) {
      return (obj: double.infinity, etaFv: 0.0, used: 0);
    }
    // Exact analytical minimizer of J(etaCl, etaFv) with respect to etaFv.
    final etaFv = (invSigma2 * sumResid) / (m * invSigma2 + invOmegaFv2);
    var sse = 0.0;
    for (final r in resids) {
      final diff = r - etaFv;
      sse += diff * diff;
    }
    final obj =
        0.5 * invSigma2 * sse +
        0.5 * invOmegaCl2 * etaCl * etaCl +
        0.5 * invOmegaFv2 * etaFv * etaFv;
    return (obj: obj, etaFv: etaFv, used: m);
  }

  // Coarse grid scan to find global basin before golden-section refinement.
  const gridSteps = 24;
  final lo = params.minEtaCl;
  final hi = params.maxEtaCl;
  final step = (hi - lo) / gridSteps;

  var bestIdx = -1;
  var bestEval = (obj: double.infinity, etaFv: 0.0, used: 0);
  var bestEtaCl = 0.0;
  for (var i = 0; i <= gridSteps; i++) {
    final cand = lo + i * step;
    final ev = evalAt(cand);
    if (ev.obj < bestEval.obj) {
      bestEval = ev;
      bestIdx = i;
      bestEtaCl = cand;
    }
  }
  if (bestIdx < 0 || !bestEval.obj.isFinite || bestEval.used == 0) {
    return null;
  }

  var a = math.max(lo, bestEtaCl - step);
  var b = math.min(hi, bestEtaCl + step);
  const invPhi = 0.6180339887498949;
  var c = b - invPhi * (b - a);
  var d = a + invPhi * (b - a);
  var fc = evalAt(c);
  var fd = evalAt(d);

  for (var iter = 0; iter < 24 && (b - a) > 1e-5; iter++) {
    if (fc.obj <= fd.obj) {
      b = d;
      d = c;
      fd = fc;
      c = b - invPhi * (b - a);
      fc = evalAt(c);
    } else {
      a = c;
      c = d;
      fc = fd;
      d = a + invPhi * (b - a);
      fd = evalAt(d);
    }
  }

  final mid = 0.5 * (a + b);
  final fMid = evalAt(mid);
  if (fMid.obj < bestEval.obj) {
    bestEval = fMid;
    bestEtaCl = mid;
  }
  if (fc.obj < bestEval.obj) {
    bestEval = fc;
    bestEtaCl = c;
  }
  if (fd.obj < bestEval.obj) {
    bestEval = fd;
    bestEtaCl = d;
  }

  return IndividualPkMapEstimate(
    clMultiplier: math.exp(bestEtaCl),
    fvMultiplier: math.exp(bestEval.etaFv),
    etaCl: bestEtaCl,
    etaFv: bestEval.etaFv,
    usedObsCount: bestEval.used,
    objectiveValue: bestEval.obj,
  );
}

