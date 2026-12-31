import 'dart:math' as math;

import '../types.dart';
import 'math.dart';

double biExponentialAmount(
  double tau,
  double doseMg,
  Map<String, double> parameters,
  double molarFactor,
) {
  if (tau < 0 || doseMg <= 0) return 0;
  final f = (parameters['bioavailability'] ?? 0.88) * molarFactor;
  final ka = parameters['ka'] ?? 0.5;
  final alpha = parameters['alpha'] ?? 0.25;
  final hl = parameters['half_life'] ?? 0;
  final beta = parameters['beta'] ?? (hl > 0 ? math.ln2 / hl : math.ln2 / 43.9);
  final wFast = parameters['w_fast'] ?? 5.2786;
  final wSlow =
      parameters['w_slow'] ?? (14.0 / (0.0035 * 60.0) - wFast / alpha) * beta;

  final fast = wFast > 0
      ? stable2StepAmount(tau, doseMg, f * wFast, ka, alpha)
      : 0.0;
  final slow = wSlow > 0
      ? stable2StepAmount(tau, doseMg, f * wSlow, ka, beta)
      : 0.0;
  final total = fast + slow;
  return total > 0 ? total : 0;
}

double ivBolusAmount(double tau, double doseMg, double ke, [double f = 1.0]) {
  if (tau < 0 || doseMg <= 0 || f <= 0) return 0;
  final safeKe = math.max(0.0, ke);
  final val = doseMg * f * math.exp(-safeKe * tau);
  return val > 0 ? val : 0;
}

List<double> simulateWidmarkAlcohol(
  List<double> timeH,
  List<DoseRecord> doses,
  double weightKg,
  Map<String, double> parameters,
) {
  final n = timeH.length;
  if (n == 0) return const [];

  final safeWeight = math.max(1.0, weightKg > 0 ? weightKg : 60.0);
  final rawR = parameters['widmark_r'];
  final widmarkR = (rawR != null && rawR > 0) ? rawR : 0.615;
  final vdDl = widmarkR * safeWeight * 10.0;
  final rawKa = parameters['ka'];
  final ka = (rawKa != null && rawKa > 0) ? rawKa : 2.5;
  final rawVmax = parameters['widmark_vmax_mg_dl_h'];
  final vmax = (rawVmax != null && rawVmax > 0) ? rawVmax : 15.0;
  final rawKm = parameters['widmark_km_mg_dl'];
  final km = (rawKm != null && rawKm > 0) ? rawKm : 5.0;
  final rawBio = parameters['bioavailability'];
  final f = (rawBio != null && rawBio > 0) ? rawBio : 1.0;

  final sortedDoses = doses.where((d) => d.doseAmount > 0).toList()
    ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

  final out = List<double>.filled(n, 0.0);
  if (sortedDoses.isEmpty) return out;

  final startTime = timeH.first;
  final simStart = math.min(startTime, sortedDoses.first.timestamp);

  var gutConcEq = 0.0;
  var centralConc = 0.0;
  var doseIdx = 0;

  while (doseIdx < sortedDoses.length &&
      sortedDoses[doseIdx].timestamp <= simStart) {
    gutConcEq += (sortedDoses[doseIdx].doseAmount * f) / vdDl;
    doseIdx++;
  }

  const maxSubStepH = 0.04;
  void integrateSegment(double tFrom, double tTo) {
    var t = tFrom;
    while (t < tTo - 1e-12) {
      final nextDose = doseIdx < sortedDoses.length
          ? sortedDoses[doseIdx]
          : null;
      final segTarget = (nextDose != null && nextDose.timestamp <= tTo)
          ? nextDose.timestamp
          : tTo;

      if (gutConcEq <= 1e-12 && centralConc <= 1e-12) {
        t = segTarget;
      } else {
        while (t < segTarget - 1e-12) {
          final dt = math.min(maxSubStepH, segTarget - t);
          final dGut1 = -ka * gutConcEq;
          final elim1 = centralConc > 0
              ? (vmax * centralConc) / (km + centralConc)
              : 0.0;
          final dCent1 = ka * gutConcEq - elim1;

          final gutMid = math.max(0.0, gutConcEq + 0.5 * dt * dGut1);
          final centMid = math.max(0.0, centralConc + 0.5 * dt * dCent1);

          final dGut2 = -ka * gutMid;
          final elim2 = centMid > 0 ? (vmax * centMid) / (km + centMid) : 0.0;
          final dCent2 = ka * gutMid - elim2;

          gutConcEq = math.max(0.0, gutConcEq + dt * dGut2);
          centralConc = math.max(0.0, centralConc + dt * dCent2);
          t += dt;
          if (gutConcEq <= 1e-12 && centralConc <= 1e-12) {
            gutConcEq = 0.0;
            centralConc = 0.0;
            t = segTarget;
            break;
          }
        }
      }

      if (nextDose != null && (t - nextDose.timestamp).abs() <= 1e-9) {
        while (doseIdx < sortedDoses.length &&
            (sortedDoses[doseIdx].timestamp - t).abs() <= 1e-9) {
          gutConcEq += (sortedDoses[doseIdx].doseAmount * f) / vdDl;
          doseIdx++;
        }
      }
    }
  }

  var curT = simStart;
  for (var i = 0; i < n; i++) {
    final targetT = timeH[i];
    if (targetT > curT) {
      integrateSegment(curT, targetT);
      curT = targetT;
    }
    out[i] = targetT < sortedDoses.first.timestamp ? 0.0 : centralConc;
  }

  return out;
}
