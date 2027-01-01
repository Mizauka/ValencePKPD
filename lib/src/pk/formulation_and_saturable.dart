import 'dart:math' as math;
import 'dart:typed_data';

import '../types.dart';
import 'math.dart';
import 'one_comp.dart';

const Set<String> _kOralMealRoutes = {'oral', 'po'};

/// Computes the oral gastric-emptying lag shift (hours) from [extras] and [drug]
/// (`spec/20` §20.5, `spec/30` §30.15).
///
/// Non-oral routes and `widmark_bac` return `0.0`.
double resolveMealOnsetLagH({
  required String route,
  required DrugRecord drug,
  DoseExtras? extras,
}) {
  if (drug.modelType == ModelType.widmarkBac) return 0.0;
  final r = (route.isEmpty ? 'oral' : route).trim().toLowerCase();
  if (!_kOralMealRoutes.contains(r)) return 0.0;
  final meal = extras?.mealState;
  if (meal == null || meal.baseDelayH <= 0) return 0.0;
  return meal.baseDelayH * drug.effectiveMealLagScale;
}

/// Exact analytical central-compartment amount (mg) at `t >= 0` for a constant
/// or linearly ascending (`w(u) = 0.25 + 1.50*(u/T)`) zero-order release window
/// of total absorbed mass `massMg` over `durationH` eliminated at rate `ke`.
///
/// Conserves `AUC = massMg / ke` identically in both flat and ascending modes.
double zeroOrderReleaseAmount({
  required double tau,
  required double massMg,
  required double durationH,
  required double ke,
  bool ascending = false,
}) {
  if (tau <= 0 || massMg <= 0 || !ke.isFinite || ke <= 0) return 0.0;
  // Match OROS osmotic core onset lag (0.70 h) and 6.3 h pump span when ascending
  // if caller uses canonical 7 h OROS specification; otherwise honor durationH.
  final coreLag = ascending ? math.min(0.70, durationH * 0.1) : 0.0;
  final t = tau - coreLag;
  if (t <= 0) return 0.0;
  final dur = math.max(1e-6, durationH - coreLag);

  if (!ascending) {
    final activeT = math.min(t, dur);
    final during = massMg * (1.0 - math.exp(-ke * activeT)) / (ke * dur);
    if (t <= dur) return math.max(0.0, during);
    return math.max(0.0, during * math.exp(-ke * (t - dur)));
  }

  // Ascending ramp rate: R(u) = (massMg / dur) * (0.25 + 1.50 * (u / dur))
  // Integral_{0..dur} R(u) du = massMg * (0.25 + 0.75) = massMg (exact mass conservation).
  // Let a = 0.25 * massMg / dur, b = 1.50 * massMg / (dur * dur).
  // For s in [0, dur]:
  //   A(s) = int_0^s (a + b*u) * exp(-ke*(s - u)) du
  //        = a*(1 - e^{-ke*s})/ke + b*(s/ke - (1 - e^{-ke*s})/ke^2)
  final a = 0.25 * massMg / dur;
  final b = 1.50 * massMg / (dur * dur);
  final s = math.min(t, dur);
  final oneMinusExp = 1.0 - math.exp(-ke * s);
  final termA = a * oneMinusExp / ke;
  final termB = (ke * s < 1e-4)
      ? 0.5 * b * s * s * (1.0 - (ke * s) / 3.0)
      : b * (s / ke - oneMinusExp / (ke * ke));
  final atS = math.max(0.0, termA + termB);
  if (t <= dur) return atS;
  return atS * math.exp(-ke * (t - dur));
}

/// Convolves a bolus amount kernel `f(tau)` uniformly across an intake span
/// `consumptionDurationH > 0` via 8-point Gauss-Legendre / midpoint quadrature.
double convolveOverConsumption({
  required double tau,
  required double consumptionDurationH,
  required double Function(double shiftedTau) evalBolus,
}) {
  if (tau <= 0) return 0.0;
  if (consumptionDurationH <= 1e-6) return evalBolus(tau);
  const steps = 12;
  var sum = 0.0;
  for (var k = 0; k < steps; k++) {
    final offset = ((k + 0.5) / steps) * consumptionDurationH;
    final u = tau - offset;
    if (u > 0) sum += evalBolus(u);
  }
  return sum / steps;
}

/// Evaluates multi-phase extended-release central-compartment amount (mg) at
/// `tau` hours post-dose (`spec/30` §30.15).
///
/// Sums each [ReleasePhaseSpec] on systemic elimination [ke] with base oral
/// bioavailability [baseF], [ReleaseProfile.relativeBioavailability], and
/// [molarFactor].
double releaseProfileAmount({
  required double tau,
  required double doseMg,
  required ReleaseProfile profile,
  required double baseKa,
  required double ke,
  required double baseF,
  double molarFactor = 1.0,
  double mealLagH = 0.0,
  double consumptionDurationH = 0.0,
}) {
  if (tau <= 0 || doseMg <= 0 || ke <= 0 || baseF <= 0) return 0.0;
  final effectiveF = baseF * profile.relativeBioavailability * molarFactor;
  if (effectiveF <= 0) return 0.0;

  double bolusAt(double t) {
    if (t <= 0) return 0.0;
    var sum = 0.0;
    for (final phase in profile.phases) {
      final localT = t - (phase.lagH + mealLagH);
      if (localT <= 0) continue;
      final phaseDose = doseMg * phase.fraction;
      switch (phase.kind) {
        case ReleasePhaseKind.firstOrder:
          final phaseKa =
              phase.ka ??
              (phase.tmaxH != null && phase.tmaxH! > 0
                  ? solveKaFromTmax(ke, phase.tmaxH!)
                  : baseKa);
          sum += oneCompartmentAmount(
            localT,
            phaseDose,
            OneCompartmentParams(ka: phaseKa, ke: ke, f: effectiveF),
          );
        case ReleasePhaseKind.firstOrderHalfLife:
          final phaseKa = math.ln2 / math.max(1e-6, phase.halfLifeH!);
          sum += oneCompartmentAmount(
            localT,
            phaseDose,
            OneCompartmentParams(ka: phaseKa, ke: ke, f: effectiveF),
          );
        case ReleasePhaseKind.zeroOrder:
          sum += zeroOrderReleaseAmount(
            tau: localT,
            massMg: phaseDose * effectiveF,
            durationH: phase.durationH!,
            ke: ke,
            ascending: phase.ascending,
          );
      }
    }
    return sum;
  }

  return convolveOverConsumption(
    tau: tau,
    consumptionDurationH: consumptionDurationH,
    evalBolus: bolusAt,
  );
}

/// Estimates the slowest terminal decay rate (`h^-1`) and release end (`h`) for
/// a [ReleaseProfile], ensuring adaptive grid horizons never clip flip-flop
/// slow-absorption tails (e.g. serdexmethylphenidate).
({double minRate, double maxLagPlusSpanH}) releaseProfileHorizonBounds({
  required ReleaseProfile profile,
  required double baseKa,
  required double ke,
  double mealLagH = 0.0,
  double consumptionDurationH = 0.0,
}) {
  var minRate = ke > 0 ? ke : 0.1;
  var maxSpan = 0.0;
  for (final phase in profile.phases) {
    final start = phase.lagH + mealLagH;
    switch (phase.kind) {
      case ReleasePhaseKind.firstOrder:
        final ka =
            phase.ka ??
            (phase.tmaxH != null && phase.tmaxH! > 0
                ? solveKaFromTmax(ke, phase.tmaxH!)
                : baseKa);
        if (ka > 0 && ka < minRate) minRate = ka;
        final peak = (phase.tmaxH != null && phase.tmaxH! > 0)
            ? phase.tmaxH!
            : ((ka - ke).abs() < 1e-6
                  ? 1.0 / ke
                  : math.log(ka / ke) / (ka - ke));
        if (start + math.max(0.0, peak) > maxSpan) {
          maxSpan = start + math.max(0.0, peak);
        }
      case ReleasePhaseKind.firstOrderHalfLife:
        final ka = math.ln2 / math.max(1e-6, phase.halfLifeH!);
        if (ka > 0 && ka < minRate) minRate = ka;
        if (start + phase.halfLifeH! * 2.0 > maxSpan) {
          maxSpan = start + phase.halfLifeH! * 2.0;
        }
      case ReleasePhaseKind.zeroOrder:
        if (start + phase.durationH! > maxSpan) {
          maxSpan = start + phase.durationH!;
        }
    }
  }
  return (minRate: minRate, maxLagPlusSpanH: maxSpan + consumptionDurationH);
}

/// Result of general event-segmented RK4 Michaelis-Menten simulation (§30.16).
class SaturableSimulationResult {
  const SaturableSimulationResult({
    required this.parentMgL,
    this.metaboliteMgL,
  });

  /// Central-compartment physical concentration of parent/drug in `mg/L` (`µg/mL`).
  final Float64List parentMgL;

  /// Optional physical active-metabolite concentration in `mg/L` when
  /// [SaturableMode.activation] is active.
  final Float64List? metaboliteMgL;
}

/// Event-segmented classical 4th-order Runge-Kutta (RK4) integrator for general
/// capacity-limited Michaelis-Menten elimination & saturable prodrug
/// bioactivation (`spec/30` §30.16).
///
/// Hard-splits integration at every dose onset timestamp (after meal lag) so
/// step boundaries never straddle discontinuous bolus injections.
///
/// State equations:
/// - **Elimination mode** (`[G_mg, C_mg_L]`):
///   `dG/dt = -ka * G`
///   `dC/dt = (ka * G) / Vd_L - Vmax_conc * C / (Km + C) * clMult(t)`
/// - **Activation mode** (`[G_mg, C_parent_mg_L, C_met_mg_L]`):
///   `dG/dt = -ka * G`
///   `v_act = Vmax_conc * C_p / (Km + C_p) * actMult(t)`
///   `dC_p/dt = (ka * G) / Vd_p_L - k_renal * C_p - v_act`
///   `dC_m/dt = f_conv * mwRatio * (Vd_p_L / Vd_m_L) * v_act - k_em * clMult(t) * C_m`
SaturableSimulationResult simulateSaturableRk4({
  required List<double> timeH,
  required List<
    ({
      double effectiveOnsetH,
      double absorbedParentMg,
      double ka,
    })
  >
  doses,
  required SaturableKineticsSpec spec,
  required double vdParentL,
  required double effectiveWeightKg,
  double clMultiplierConst = 1.0,
  double Function(double timeH)? dynamicClMultAt,
  double Function(double timeH)? dynamicActMultAt,
  ActiveMetaboliteSpec? metaboliteSpec,
  double parentMolecularWeight = 0.0,
  double alloFactor = 1.0,
}) {
  final n = timeH.length;
  final parentOut = Float64List(n);
  final tracksMet =
      spec.mode == SaturableMode.activation && metaboliteSpec != null;
  final metOut = tracksMet ? Float64List(n) : null;
  if (n == 0 || doses.isEmpty || vdParentL <= 0) {
    return SaturableSimulationResult(
      parentMgL: parentOut,
      metaboliteMgL: metOut,
    );
  }

  final sorted = List.of(doses)
    ..removeWhere((d) => d.absorbedParentMg <= 0)
    ..sort((a, b) => a.effectiveOnsetH.compareTo(b.effectiveOnsetH));
  if (sorted.isEmpty) {
    return SaturableSimulationResult(
      parentMgL: parentOut,
      metaboliteMgL: metOut,
    );
  }

  final km = math.max(1e-6, spec.kmMgL);
  // Total Vmax in mg/h -> central concentration rate Vmax / Vd_L (mg/L/h).
  // Scales by `alloFactor` when `allometric_weight` is enabled on the drug.
  final vmaxTotalMgH =
      spec.vmaxMgHKg *
      math.max(1.0, effectiveWeightKg) *
      clMultiplierConst *
      alloFactor;
  final vmaxConc = vmaxTotalMgH / vdParentL;
  final parentRenalKe = math.max(0.0, spec.parentRenalKe) * alloFactor;

  double metKeBase = 0.0;
  double metConvConcScale = 0.0;
  if (tracksMet) {
    final met = metaboliteSpec;
    metKeBase = (math.ln2 / math.max(1e-4, met.halfLife)) * alloFactor;
    final vdMetL = math.max(
      1e-3,
      met.volumeOfDistribution * math.max(1.0, effectiveWeightKg),
    );
    final metMw =
        (met.molecularWeight != null && met.molecularWeight! > 0)
        ? met.molecularWeight!
        : parentMolecularWeight;
    final mwRatio =
        (metMw > 0 && parentMolecularWeight > 0)
        ? (metMw / parentMolecularWeight)
        : 1.0;
    metConvConcScale = met.formationFrac * mwRatio * (vdParentL / vdMetL);
  }

  // Group gut pools by ka so mixed-route doses preserve exact individual ka.
  final kaValues = <double>[];
  final doseKaIdx = <int>[];
  for (final d in sorted) {
    final safeKa = d.ka > 0 ? d.ka : 1.0;
    var found = -1;
    for (var k = 0; k < kaValues.length; k++) {
      if ((kaValues[k] - safeKa).abs() < 1e-6) {
        found = k;
        break;
      }
    }
    if (found < 0) {
      found = kaValues.length;
      kaValues.add(safeKa);
    }
    doseKaIdx.add(found);
  }

  final gutMg = Float64List(kaValues.length);
  var cParent = 0.0;
  var cMet = 0.0;

  final simStart = math.min(timeH.first, sorted.first.effectiveOnsetH);
  var dosePtr = 0;
  while (dosePtr < sorted.length &&
      sorted[dosePtr].effectiveOnsetH <= simStart + 1e-12) {
    gutMg[doseKaIdx[dosePtr]] += sorted[dosePtr].absorbedParentMg;
    dosePtr++;
  }

  // 1-minute to 2.4-minute sub-step (1/30 h = 2 min) keeps RK4 local truncation
  // error < 1e-7 across stiff high-ka and sub-Km transitions.
  const maxStepH = 1.0 / 30.0;

  bool allEmpty() {
    if (cParent > 1e-11 || cMet > 1e-11) return false;
    for (var k = 0; k < gutMg.length; k++) {
      if (gutMg[k] > 1e-11) return false;
    }
    return true;
  }

  void rk4SubStep(double t, double h) {
    // Exact analytical decay for linear gut depots across [t, t + h]:
    // G(t + d) = G(t) * exp(-ka * d).
    double absorptionFluxAt(double offset) {
      var fluxMgH = 0.0;
      for (var k = 0; k < gutMg.length; k++) {
        final g = gutMg[k];
        if (g > 1e-14) {
          final ka = kaValues[k];
          fluxMgH += ka * g * math.exp(-ka * offset);
        }
      }
      return fluxMgH / vdParentL;
    }

    (double dCp, double dCm) rhs(double offset, double cp, double cm) {
      final safeCp = cp > 0 ? cp : 0.0;
      final safeCm = cm > 0 ? cm : 0.0;
      final tEval = t + offset;
      final absRate = absorptionFluxAt(offset);
      final clMult = dynamicClMultAt != null ? dynamicClMultAt(tEval) : 1.0;

      if (spec.mode == SaturableMode.elimination) {
        final elim = safeCp > 0
            ? (vmaxConc * clMult * safeCp) / (km + safeCp)
            : 0.0;
        return (absRate - elim, 0.0);
      } else {
        final actMult = dynamicActMultAt != null
            ? dynamicActMultAt(tEval)
            : 1.0;
        final vAct = safeCp > 0
            ? (vmaxConc * actMult * safeCp) / (km + safeCp)
            : 0.0;
        final dCp = absRate - parentRenalKe * safeCp - vAct;
        final dCm = tracksMet
            ? (metConvConcScale * vAct - metKeBase * clMult * safeCm)
            : 0.0;
        return (dCp, dCm);
      }
    }

    final (k1p, k1m) = rhs(0.0, cParent, cMet);
    final (k2p, k2m) = rhs(
      0.5 * h,
      math.max(0.0, cParent + 0.5 * h * k1p),
      math.max(0.0, cMet + 0.5 * h * k1m),
    );
    final (k3p, k3m) = rhs(
      0.5 * h,
      math.max(0.0, cParent + 0.5 * h * k2p),
      math.max(0.0, cMet + 0.5 * h * k2m),
    );
    final (k4p, k4m) = rhs(
      h,
      math.max(0.0, cParent + h * k3p),
      math.max(0.0, cMet + h * k3m),
    );

    cParent = math.max(
      0.0,
      cParent + (h / 6.0) * (k1p + 2.0 * k2p + 2.0 * k3p + k4p),
    );
    if (tracksMet) {
      cMet = math.max(
        0.0,
        cMet + (h / 6.0) * (k1m + 2.0 * k2m + 2.0 * k3m + k4m),
      );
    }
    for (var k = 0; k < gutMg.length; k++) {
      if (gutMg[k] > 0) {
        gutMg[k] *= math.exp(-kaValues[k] * h);
      }
    }
  }

  void advanceTo(double curFrom, double targetT) {
    var t = curFrom;
    while (t < targetT - 1e-12) {
      final nextOnset = dosePtr < sorted.length
          ? sorted[dosePtr].effectiveOnsetH
          : double.infinity;
      final segEnd = nextOnset <= targetT ? nextOnset : targetT;

      if (allEmpty()) {
        cParent = 0.0;
        cMet = 0.0;
        for (var k = 0; k < gutMg.length; k++) {
          gutMg[k] = 0.0;
        }
        t = segEnd;
      } else {
        while (t < segEnd - 1e-12) {
          final h = math.min(maxStepH, segEnd - t);
          rk4SubStep(t, h);
          t += h;
          if (allEmpty()) {
            cParent = 0.0;
            cMet = 0.0;
            for (var k = 0; k < gutMg.length; k++) {
              gutMg[k] = 0.0;
            }
            t = segEnd;
            break;
          }
        }
      }

      while (dosePtr < sorted.length &&
          (sorted[dosePtr].effectiveOnsetH - t).abs() <= 1e-9) {
        gutMg[doseKaIdx[dosePtr]] += sorted[dosePtr].absorbedParentMg;
        dosePtr++;
      }
    }
  }

  var curT = simStart;
  for (var i = 0; i < n; i++) {
    final targetT = timeH[i];
    if (targetT > curT) {
      advanceTo(curT, targetT);
      curT = targetT;
    }
    if (targetT >= sorted.first.effectiveOnsetH - 1e-12) {
      parentOut[i] = cParent;
      if (metOut != null) metOut[i] = cMet;
    }
  }

  return SaturableSimulationResult(
    parentMgL: parentOut,
    metaboliteMgL: metOut,
  );
}

/// Safe integration horizon (hours) for a capacity-limited dose trajectory.
double estimateSaturableHorizonH({
  required double totalAbsorbedMg,
  required SaturableKineticsSpec spec,
  required double effectiveWeightKg,
  required double minKa,
  ActiveMetaboliteSpec? metaboliteSpec,
  double alloFactor = 1.0,
}) {
  final vmaxTotalMgH = math.max(
    1e-4,
    spec.vmaxMgHKg * math.max(1.0, effectiveWeightKg) * alloFactor,
  );
  final linearSpan = totalAbsorbedMg / vmaxTotalMgH;
  final absSpan = 8.0 / math.max(0.05, minKa);
  final metTail = metaboliteSpec != null ? metaboliteSpec.halfLife * 10.0 : 0.0;
  return (linearSpan + absSpan + metTail + 24.0).clamp(48.0, 24.0 * 30.0);
}
