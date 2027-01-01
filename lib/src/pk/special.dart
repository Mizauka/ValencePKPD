import 'dart:math' as math;

import '../types.dart';
import 'math.dart';

double biExponentialAmount(
  double tau,
  double doseMg,
  Map<String, double> parameters,
  double molarFactor, {
  double weightKg = 60.0,
  double alloFactor = 1.0,
  bool halfLifeApparent = false,
}) {
  if (tau < 0 || doseMg <= 0) return 0;
  final safeWeight = weightKg.isFinite && weightKg > 0 ? weightKg : 60.0;
  final safeAllo = alloFactor.isFinite && alloFactor > 0 ? alloFactor : 1.0;

  final f = (parameters['bioavailability'] ?? 0.88) * molarFactor;
  final ka = parameters['ka'] ?? 0.5;
  final baseAlpha = parameters['alpha'] ?? 0.25;
  final hl = parameters['half_life'] ?? 0;
  final baseBeta =
      parameters['beta'] ?? (hl > 0 ? math.ln2 / hl : math.ln2 / 43.9);
  final alpha = baseAlpha * safeAllo;
  // A beta derived from an apparent (release-limited) half-life is not
  // systemic elimination and takes no allometric clearance scaling; an
  // explicit beta parameter remains systemic.
  final beta =
      baseBeta *
      ((halfLifeApparent && parameters['beta'] == null) ? 1.0 : safeAllo);

  var wFast = parameters['w_fast'] ?? 5.2786;
  final double wSlow;
  if (parameters['w_slow'] != null) {
    wSlow = parameters['w_slow']!;
  } else {
    // Derive slow-phase weight from AUC = D*F/CL -> wFast/alpha + wSlow/beta = Vd/CL.
    final vdPerKg = (parameters['volume_of_distribution'] ?? 14.0) > 0
        ? (parameters['volume_of_distribution'] ?? 14.0)
        : 14.0;
    final rawClTotal = parameters['cl_l_per_h'];
    final rawClPerKg = parameters['cl_per_kg'];
    final rawK10 = parameters['k10'] ?? parameters['k_clear'];
    final double invK10Base;
    if (rawK10 != null && rawK10 > 0) {
      invK10Base = 1.0 / rawK10;
    } else if (rawClTotal != null && rawClTotal > 0) {
      invK10Base = (vdPerKg * safeWeight) / rawClTotal;
    } else {
      // Default 3.5 mL/min/kg = 0.21 L/h/kg (CPA reference clearance per kg).
      final clPerKg = (rawClPerKg != null && rawClPerKg > 0)
          ? rawClPerKg
          : 0.21;
      invK10Base = vdPerKg / clPerKg;
    }
    final targetInvK10 = invK10Base / safeAllo;
    final derivedSlow = (targetInvK10 - wFast / alpha) * beta;
    if (derivedSlow >= 0) {
      wSlow = derivedSlow;
    } else {
      // Guard against negative slow-phase weight inflating AUC when wFast/alpha
      // already exceeds Vd/CL: rescale wFast to conserve AUC = D*F/CL.
      wFast = math.max(0.0, targetInvK10 * alpha);
      wSlow = 0.0;
    }
  }

  final fast = wFast > 0
      ? stable2StepAmount(tau, doseMg, f * wFast, ka, alpha)
      : 0.0;
  final slow = wSlow > 0
      ? stable2StepAmount(tau, doseMg, f * wSlow, ka, beta)
      : 0.0;
  final total = fast + slow;
  return total > 0 ? total : 0;
}

/// First-order parent -> active metabolite cascade amount (mg of metabolite)
/// evaluated via [stable3StepAmount] (for extravascular absorption `ka > 0`)
/// or [stable2StepAmount] (for IV bolus `isIvBolus == true`).
///
/// Exact mass-balance ODE:
///   dA_g/dt = -ka * A_g
///   dA_p/dt = ka * A_g - k_ep * A_p
///   dA_m/dt = f_m * k_ep * A_p - k_em * A_m
///
/// The second compartment pole is strictly the parent's total elimination
/// rate [parentKe]; there is no separate formation-rate parameter, since
/// formation is a fraction `f_m` of parent elimination.
double activeMetaboliteAmount({
  required double tau,
  required double doseMg,
  required double parentF,
  required double ka,
  required double parentKe,
  required double kElimMet,
  required double formationFrac,
  double molarMassRatio = 1.0,
  bool isIvBolus = false,
  bool presystemic = false,
  double oralAbsorptionFrac = 1.0,
}) {
  if (tau < 0 ||
      doseMg <= 0 ||
      formationFrac <= 0 ||
      !parentKe.isFinite ||
      parentKe <= 0 ||
      kElimMet <= 0) {
    return 0.0;
  }
  final effectiveParentKe = parentKe;
  var total = 0.0;
  if (parentF > 0) {
    final fMetSys = parentF * formationFrac * molarMassRatio;
    if (fMetSys > 0 && fMetSys.isFinite) {
      total += (isIvBolus || ka <= 0)
          ? stable2StepAmount(tau, doseMg, fMetSys, effectiveParentKe, kElimMet)
          : stable3StepAmount(
              tau,
              doseMg,
              fMetSys,
              ka,
              effectiveParentKe,
              kElimMet,
            );
    }
  }
  // Presystemic hepatic/gut first-pass conversion (§30.11): fraction
  // max(0, f_a - F_parent) * f_m enters the metabolite compartment directly at
  // absorption rate ka without traversing systemic parent distribution.
  if (presystemic && !isIvBolus && ka > 0) {
    final fa = oralAbsorptionFrac.clamp(0.0, 1.0);
    final firstPassExtracted = fa - math.max(0.0, parentF);
    if (firstPassExtracted > 1e-9) {
      final fMetFirstPass =
          firstPassExtracted * formationFrac * molarMassRatio;
      if (fMetFirstPass > 0 && fMetFirstPass.isFinite) {
        total += stable2StepAmount(tau, doseMg, fMetFirstPass, ka, kElimMet);
      }
    }
  }
  return total;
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
  Map<String, double> parameters, {
  double? widmarkROverride,
}) {
  final n = timeH.length;
  if (n == 0) return const [];

  final safeWeight = math.max(1.0, weightKg > 0 ? weightKg : 60.0);
  final rawR = parameters['widmark_r'];
  final widmarkR =
      (widmarkROverride != null &&
          widmarkROverride.isFinite &&
          widmarkROverride > 0)
      ? widmarkROverride
      : ((rawR != null && rawR > 0) ? rawR : 0.615);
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
