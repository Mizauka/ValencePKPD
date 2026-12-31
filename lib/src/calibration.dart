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
  });

  final double tau;
  final double theta;
  final double sigma;
  final double mu;
}

final OUKalmanParams kDefaultOUKalmanParams = OUKalmanParams(
  tau: 0.198,
  theta: math.ln2 / (7.0 * 24.0),
  sigma: 0.02,
  mu: 0.0,
);

class OUKalmanResult {
  const OUKalmanResult({
    required this.m,
    required this.p,
    required this.usedObsCount,
  });

  final Float64List m;
  final Float64List p;
  final int usedObsCount;
}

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
    );
  }

  final tau2 = pConfig.tau * pConfig.tau;
  final pInf = (pConfig.sigma * pConfig.sigma) / (2 * pConfig.theta);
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
    return OUKalmanResult(
      m: Float64List(n)..fillRange(0, n, pConfig.mu),
      p: Float64List(n)..fillRange(0, n, pInf),
      usedObsCount: 0,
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
  final mFwd = Float64List(gridN);
  final pFwd = Float64List(gridN);
  final mPred = Float64List(gridN);
  final pPred = Float64List(gridN);

  var m = pConfig.mu;
  var p = pInf;
  var labPtr = 0;

  for (var i = 0; i < gridN; i++) {
    if (i > 0) {
      final dt = grid[i] - grid[i - 1];
      if (dt > 0) {
        final phi = math.exp(-pConfig.theta * dt);
        final q = pInf * (1.0 - phi * phi);
        m = pConfig.mu + phi * (m - pConfig.mu);
        p = phi * phi * p + q;
      }
    }

    mPred[i] = m;
    pPred[i] = p;

    while (labPtr < labObs.length &&
        (labObs[labPtr].$1 - grid[i]).abs() < 1e-9) {
      final s = p + tau2;
      final k = p / s;
      m += k * (labObs[labPtr].$2 - m);
      p = (1.0 - k) * p;
      labPtr++;
    }

    mFwd[i] = m;
    pFwd[i] = math.max(p, 1e-12);
  }

  final mSmooth = Float64List.fromList(mFwd);
  final pSmooth = Float64List.fromList(pFwd);

  for (var i = gridN - 2; i >= 0; i--) {
    final dt = grid[i + 1] - grid[i];
    if (dt <= 0) continue;
    final phi = math.exp(-pConfig.theta * dt);
    final predVar = pPred[i + 1];
    final gain = predVar > 1e-12 ? (pFwd[i] * phi) / predVar : 0.0;
    mSmooth[i] = mFwd[i] + gain * (mSmooth[i + 1] - mPred[i + 1]);
    pSmooth[i] = math.max(
      1e-9,
      pFwd[i] + gain * gain * (pSmooth[i + 1] - predVar),
    );
  }

  final outM = Float64List(n);
  final outP = Float64List(n);
  for (var i = 0; i < n; i++) {
    final gIdx = simToGridIdx[i];
    outM[i] = mSmooth[gIdx];
    outP[i] = pSmooth[gIdx];
  }

  return OUKalmanResult(m: outM, p: outP, usedObsCount: labObs.length);
}

CalibrationBand? generateCalibrationBand(
  CalibrationModelType model,
  List<double> simTimeH,
  List<double> simConc,
  List<LabResult> labs,
  String simUnit,
  double molecularWeight,
) {
  final n = simTimeH.length;
  if (n == 0 || labs.isEmpty) return null;

  if (model == CalibrationModelType.ouKalman) {
    final res = buildOUKalman(
      simTimeH,
      simConc,
      labs,
      simUnit,
      molecularWeight,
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

      calibrated[i] = c0 * math.exp(m + 0.5 * p);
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
  );
}
