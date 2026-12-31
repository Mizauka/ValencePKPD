import 'dart:math' as math;

import '../types.dart';
import 'math.dart';
import 'one_comp.dart';

double analytic3CompartmentCascade(
  double tau,
  double doseMg,
  double f,
  double k1,
  double k2,
  double k3,
) => stable3StepAmount(tau, doseMg, f, k1, k2, k3);

/// Elimination rate implied by a stated half-life, or null. Direct
/// depot APIs must not fall to the 0.41/0.041 defaults when the record
/// states `half_life` but no explicit clearance rate.
double? _keFromHalfLife(Map<String, double> parameters) {
  final hl = parameters['half_life'];
  return (hl != null && hl.isFinite && hl > 0) ? math.ln2 / hl : null;
}

double depotInjectionAmount(
  double tau,
  double doseMg,
  Map<String, double> parameters,
  double molarFactor, {
  double? k3Override,
  double k1Scale = 1.0,
}) {
  final fracFast = (parameters['frac_fast'] ?? 0.5).clamp(0.0, 1.0);
  final k1Fast = (parameters['k1_fast'] ?? 0.1) * k1Scale;
  final k1Slow = (parameters['k1_slow'] ?? 0.01) * k1Scale;
  final k2 = parameters['hydrolysis_k2'] ?? 0.0;
  final formationFrac = parameters['formation_frac'] ?? 1.0;
  final k3 =
      k3Override ??
      parameters['depot_clearance'] ??
      parameters['k_clear'] ??
      _keFromHalfLife(parameters) ??
      0.041;

  final f = formationFrac * molarFactor;
  final doseFast = doseMg * fracFast;
  final doseSlow = doseMg * (1.0 - fracFast);

  return stable3StepAmount(tau, doseFast, f, k1Fast, k2, k3) +
      stable3StepAmount(tau, doseSlow, f, k1Slow, k2, k3);
}

double depotOralAmount(
  double tau,
  double doseMg,
  Map<String, double> parameters,
  double molarFactor, {
  double? k3Override,
}) {
  final ka = parameters['oral_ka'] ?? parameters['ka'] ?? 0.32;
  final k2 = parameters['oral_k2'] ?? 0.0;
  final k3 =
      k3Override ??
      parameters['oral_ke'] ??
      parameters['k_clear'] ??
      _keFromHalfLife(parameters) ??
      0.41;
  final oralBio =
      parameters['oral_bioavailability'] ??
      parameters['bioavailability'] ??
      0.03;
  final f = oralBio * molarFactor;
  if (k2 > 0) {
    return stable3StepAmount(tau, doseMg, f, ka, k2, k3);
  }
  return stable2StepAmount(tau, doseMg, f, ka, k3);
}

const List<({SublingualTier key, double hold, double theta})>
_sublingualAnchors = [
  (key: SublingualTier.quick, hold: 2, theta: 0.01),
  (key: SublingualTier.casual, hold: 5, theta: 0.04),
  (key: SublingualTier.standard, hold: 10, theta: 0.11),
  (key: SublingualTier.strict, hold: 15, theta: 0.18),
];

const double _sublingualKAbs = 1.8;

double _sublingualDissolveIntegral(double holdMin) {
  final kWash = math.ln2 / (5.0 / 60.0);
  const r = _sublingualKAbs + _sublingualKAbs;
  final tH = holdMin / 60.0;
  return ((_sublingualKAbs * kWash) / (kWash - r)) *
      ((1.0 - math.exp(-r * tH)) / r - (1.0 - math.exp(-kWash * tH)) / kWash);
}

double sublingualHoldToTheta(double holdMin) {
  if (!(holdMin > 0)) return 0;
  final h = math.max(1.0, holdMin);
  final last = _sublingualAnchors.last;
  if (h >= last.hold) {
    final scaled =
        last.theta *
        (_sublingualDissolveIntegral(h) /
            _sublingualDissolveIntegral(last.hold));
    return scaled.clamp(0.0, 1.0);
  }
  for (var i = 0; i < _sublingualAnchors.length - 1; i++) {
    final a = _sublingualAnchors[i];
    final b = _sublingualAnchors[i + 1];
    if (h >= a.hold && h <= b.hold) {
      final span = b.hold - a.hold;
      final frac = (h - a.hold) / (span == 0 ? 1.0 : span);
      return (a.theta + (b.theta - a.theta) * frac).clamp(0.0, 1.0);
    }
  }
  final first = _sublingualAnchors[0];
  final second = _sublingualAnchors[1];
  final span = second.hold - first.hold;
  final slope = (second.theta - first.theta) / (span == 0 ? 1.0 : span);
  return (first.theta + (h - first.hold) * slope).clamp(0.0, 1.0);
}

double resolveSublingualTheta(
  DoseExtras? extras,
  Map<String, double>? parameters,
) {
  if (extras?.sublingualTheta != null && extras!.sublingualTheta!.isFinite) {
    return extras.sublingualTheta!.clamp(0.0, 1.0);
  }
  if (extras?.sublingualHoldMin != null &&
      extras!.sublingualHoldMin!.isFinite) {
    return sublingualHoldToTheta(extras.sublingualHoldMin!);
  }
  if (extras?.sublingualTier != null) {
    final paramKey = 'sl_theta_${extras!.sublingualTier!.id}';
    if (parameters != null && parameters[paramKey] != null) {
      return parameters[paramKey]!.clamp(0.0, 1.0);
    }
    for (final a in _sublingualAnchors) {
      if (a.key == extras.sublingualTier) return a.theta;
    }
  }
  return parameters?['sl_theta_standard'] ?? 0.11;
}

double sublingualDualAmount(
  double tau,
  double doseMg,
  Map<String, double> parameters,
  double molarFactor,
  DoseExtras? extras,
  double k3,
) {
  if (tau < 0 || doseMg <= 0) return 0;

  final theta = resolveSublingualTheta(extras, parameters);
  final k1Fast = parameters['sl_ka'] ?? _sublingualKAbs;
  final k2Mucosal = parameters['hydrolysis_k2'] ?? 0.0;
  // Systemic elimination (CL / Vd) is a property of the molecule, not of the
  // absorption route: both branches share the same k3 so AUC per absorbed mg
  // (= 1 / k3) is conserved. The mucosal branch differs only in absorption
  // rate (sl_ka) and absorbed fraction (theta, bypassing first-pass loss).
  // A legacy `sl_k_elim` parameter, if present in dataset route_params, is
  // ignored. (A faster apparent post-peak decline after sublingual dosing
  // reflects distribution/absorption shape, not a route-specific clearance;
  // modelling it would require a distribution compartment, not a larger ke.)
  final k3Fast = k3;

  final k1Slow = parameters['oral_ka'] ?? 0.32;
  final k2Slow = parameters['oral_k2'] ?? 0.0;
  final oralBio = parameters['oral_bioavailability'] ?? 0.03;

  final doseMucosal = doseMg * theta;
  final doseSwallowed = doseMg * (1.0 - theta);

  final mucosal = theta > 0
      ? stable3StepAmount(
          tau,
          doseMucosal,
          molarFactor,
          k1Fast,
          k2Mucosal,
          k3Fast,
        )
      : 0.0;
  final swallowed = (1.0 - theta) > 0
      ? stable3StepAmount(
          tau,
          doseSwallowed,
          oralBio * molarFactor,
          k1Slow,
          k2Slow,
          k3,
        )
      : 0.0;

  return mucosal + swallowed;
}

double gelSiteBioavailability(
  Map<String, double> parameters,
  DoseExtras? extras,
) {
  final site = extras?.gelSite ?? GelSite.arm;
  if (site == GelSite.scrotal && parameters['gel_scrotal'] != null) {
    return parameters['gel_scrotal']!;
  }
  if (site == GelSite.thigh && parameters['gel_thigh'] != null) {
    return parameters['gel_thigh']!;
  }
  if (site == GelSite.arm && parameters['gel_arm'] != null) {
    return parameters['gel_arm']!;
  }
  return parameters['bioavailability'] ?? parameters['gel_arm'] ?? 0.05;
}

const double _patchMinGapH = 1.0;
const double _patchGraceH = 24.0;
const double _patchFallbackMaxH = 240.0;

Map<String, double> pairPatchRemovals(
  List<DoseRecord> doses,
  String Function(DoseRecord dose) getGroupKey,
) {
  final wearHoursMap = <String, double>{};

  double? getWearOverride(DoseRecord d) {
    final w = d.extras?.patchWearH;
    return (w != null && w.isFinite && w > 0) ? w : null;
  }

  final applies =
      doses.where((d) => d.route.toLowerCase() == 'patchapply').toList()
        ..sort((a, b) {
          var cmp = a.timestamp.compareTo(b.timestamp);
          if (cmp != 0) return cmp;
          final wa = getWearOverride(a) ?? double.infinity;
          final wb = getWearOverride(b) ?? double.infinity;
          cmp = wa.compareTo(wb);
          if (cmp != 0) return cmp;
          cmp = a.doseAmount.compareTo(b.doseAmount);
          if (cmp != 0) return cmp;
          cmp = (a.extras?.releaseRateUgDay ?? 0).compareTo(
            b.extras?.releaseRateUgDay ?? 0,
          );
          if (cmp != 0) return cmp;
          cmp = a.drugId.compareTo(b.drugId);
          if (cmp != 0) return cmp;
          return a.doseId.compareTo(b.doseId);
        });

  final removes =
      doses.where((d) => d.route.toLowerCase() == 'patchremove').toList()
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

  final pairedApplyIds = <String>{};
  var activeQueue = <DoseRecord>[];
  var nextIdx = 0;

  for (final rem in removes) {
    final remGroup = getGroupKey(rem);
    while (nextIdx < applies.length &&
        applies[nextIdx].timestamp <= rem.timestamp - _patchMinGapH) {
      activeQueue.add(applies[nextIdx++]);
    }

    activeQueue = activeQueue.where((app) {
      final wear = getWearOverride(app);
      return wear == null ||
          app.timestamp + wear + _patchGraceH >= rem.timestamp;
    }).toList();

    final matchIdx = activeQueue.indexWhere(
      (app) => remGroup.isEmpty || getGroupKey(app) == remGroup,
    );
    if (matchIdx >= 0) {
      final app = activeQueue[matchIdx];
      final wearH = rem.timestamp - app.timestamp;
      if (wearH > 0) wearHoursMap[app.doseId] = wearH;
      pairedApplyIds.add(app.doseId);
      activeQueue.removeAt(matchIdx);
      continue;
    }

    var k = nextIdx - 1;
    while (k >= 0 &&
        remGroup.isNotEmpty &&
        getGroupKey(applies[k]) != remGroup) {
      k--;
    }
    if (k < 0) continue;

    var start = k;
    while (start > 0 && applies[start - 1].timestamp == applies[k].timestamp) {
      start--;
    }
    for (var idx = start; idx <= k; idx++) {
      final app = applies[idx];
      if (remGroup.isNotEmpty && getGroupKey(app) != remGroup) continue;
      if (pairedApplyIds.contains(app.doseId)) continue;
      final maxHorizon = (getWearOverride(app) ?? 0) + _patchFallbackMaxH;
      if (rem.timestamp <= app.timestamp + maxHorizon &&
          rem.timestamp > app.timestamp) {
        wearHoursMap[app.doseId] = rem.timestamp - app.timestamp;
        pairedApplyIds.add(app.doseId);
        break;
      }
    }
  }

  return wearHoursMap;
}

/// Default first-order stratum corneum / dermal depot emptying rate constant
/// (`h^-1`, ~1 h half-life) applied to transdermal patches unless overridden by
/// `parameters['k_skin']` or `parameters['skin_depot_half_life']`.
const double kDefaultPatchKSkin = 0.70;

double _zeroOrderWithSkinDepotAmount({
  required double tau,
  required double rateMgH,
  required double wearH,
  required double kSkin,
  required double k3,
}) {
  final safeK3 = math.max(1e-6, k3);
  if (kSkin <= 0) {
    if (tau <= wearH) {
      return (rateMgH / safeK3) * (1.0 - math.exp(-safeK3 * tau));
    }
    return (rateMgH / safeK3) *
        (1.0 - math.exp(-safeK3 * wearH)) *
        math.exp(-safeK3 * (tau - wearH));
  }

  double duringWear(double t) {
    final diff = kSkin - safeK3;
    if (diff.abs() < 1e-7) {
      // Confluent limit kSkin -> k3: (R / k3) * (1 - (1 + k3*t) * exp(-k3*t))
      return (rateMgH / safeK3) *
          (1.0 - (1.0 + safeK3 * t) * math.exp(-safeK3 * t));
    }
    final term =
        (kSkin * math.exp(-safeK3 * t) - safeK3 * math.exp(-kSkin * t)) / diff;
    return math.max(0.0, (rateMgH / safeK3) * (1.0 - term));
  }

  if (tau <= wearH) {
    return duringWear(tau);
  }
  final u = tau - wearH;
  final aAtRemoval = duringWear(wearH);
  final skinAtRemoval = (rateMgH / kSkin) * (1.0 - math.exp(-kSkin * wearH));
  final centralDecay = aAtRemoval * math.exp(-safeK3 * u);
  final skinRelease = stable2StepAmount(u, skinAtRemoval, 1.0, kSkin, safeK3);
  return math.max(0.0, centralDecay + skinRelease);
}

double patchOrPelletAmount(
  double tau,
  double doseMg,
  Map<String, double> parameters,
  double molarFactor,
  double wearH,
  double releaseRateUGPerDay,
  double k3, {
  double? routeBioavailability,
  double? kSkinOverride,
  bool isPellet = false,
}) {
  if (tau < 0) return 0;
  final safeWear = wearH > 0 ? wearH : double.maxFinite;

  final hasNominalRate =
      releaseRateUGPerDay > 0 || (parameters['default_rate_mg_h'] ?? 0) > 0;

  if (hasNominalRate) {
    // Nominal patch release rates (e.g. 50 µg/day) represent systemic delivery
    // into circulation; never multiply by oral parameters['bioavailability']
    // unless explicitly configured for the patch/pellet route.
    final rateBio =
        (routeBioavailability != null &&
            routeBioavailability.isFinite &&
            routeBioavailability > 0)
        ? routeBioavailability
        : (parameters['patch_bioavailability'] ?? 1.0);
    final f = rateBio * molarFactor;
    final rateMgH = releaseRateUGPerDay > 0
        ? (releaseRateUGPerDay / 24000.0) * f
        : parameters['default_rate_mg_h']! * f;

    double kSkin;
    if (kSkinOverride != null && kSkinOverride.isFinite) {
      kSkin = math.max(0.0, kSkinOverride);
    } else if (parameters['k_skin'] != null &&
        parameters['k_skin']!.isFinite &&
        parameters['k_skin']! >= 0) {
      kSkin = parameters['k_skin']!;
    } else if (parameters['skin_depot_half_life'] != null &&
        parameters['skin_depot_half_life']!.isFinite &&
        parameters['skin_depot_half_life']! > 0) {
      kSkin = math.ln2 / parameters['skin_depot_half_life']!;
    } else {
      kSkin = isPellet ? 0.0 : kDefaultPatchKSkin;
    }

    return _zeroOrderWithSkinDepotAmount(
      tau: tau,
      rateMgH: rateMgH,
      wearH: safeWear,
      kSkin: kSkin,
      k3: k3,
    );
  }

  if (doseMg <= 0) return 0;
  final loadedBio =
      (routeBioavailability != null &&
          routeBioavailability.isFinite &&
          routeBioavailability > 0)
      ? routeBioavailability
      : (parameters['patch_bioavailability'] ??
            parameters['bioavailability'] ??
            1.0);
  final f = loadedBio * molarFactor;
  final k1 = parameters['patch_k1'] ?? parameters['ka'] ?? 0.0075;
  if (tau <= safeWear) {
    return oneCompartmentAmount(
      tau,
      doseMg,
      OneCompartmentParams(ka: k1, ke: k3, f: f),
    );
  }
  final atRemoval = oneCompartmentAmount(
    safeWear,
    doseMg,
    OneCompartmentParams(ka: k1, ke: k3, f: f),
  );
  return atRemoval * math.exp(-k3 * (tau - safeWear));
}
