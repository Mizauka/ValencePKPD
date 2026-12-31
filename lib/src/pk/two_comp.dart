import 'dart:math' as math;

import 'one_comp.dart';

class TwoCompartmentParams {
  const TwoCompartmentParams({
    required this.f,
    required this.ka,
    required this.alpha,
    required this.beta,
    required this.k21,
    required this.isOneCompDegenerate,
    this.betaTargetUnreachable = false,
    this.betaTargetNearSingular = false,
  });

  final double f;
  final double ka;
  final double alpha;
  final double beta;
  final double k21;
  final bool isOneCompDegenerate;

  /// True when `k21 <= betaTarget`, which is physically unreachable in a
  /// 2-compartment mammillary system (`beta < min(k10, k21)` strictly).
  /// In that regime the builder degrades explicitly to 1-compartment at the
  /// requested `betaTarget` so the stated terminal half-life is preserved.
  final bool betaTargetUnreachable;

  /// True when `betaTarget < k21 <= betaTarget / 0.9`: technically
  /// reachable, but the exact `k10 = beta*(k12+k21-beta)/(k21-beta)`
  /// diverges as `k21 -> beta+`, so clearance (and the AUC collapse
  /// `AUC = F*Dose/(k10*V1)`) is manufactured by a near-zero denominator
  /// rather than by data. The builder clamps the derivation to
  /// `betaEff = 0.9 * k21`, bounding `k10` at roughly
  /// `9 * (k12 + 0.1*k21)` and accepting a terminal slope up to ~11%
  /// slower than the stated half-life, instead of emitting a curve
  /// whose AUC has collapsed by orders of magnitude.
  final bool betaTargetNearSingular;
}

/// Fraction of `k21` used as the clamped terminal-rate target in the
/// near-singular regime (see [TwoCompartmentParams.betaTargetNearSingular]).
const double kTwoCompNearSingularBetaFraction = 0.9;

TwoCompartmentParams createTwoCompartment(
  Map<String, double> params, {
  double alloFactor = 1.0,
  bool halfLifeApparent = false,
}) {
  final safeAllo =
      (alloFactor.isFinite && alloFactor > 0) ? alloFactor : 1.0;
  final halfLife = params['half_life'] ?? 0;
  final rawBio = params['bioavailability'];
  final f = (rawBio != null && rawBio > 0) ? rawBio : 1.0;
  final rawKa = params['ka'];
  final ka = (rawKa != null && rawKa > 0) ? rawKa : 0.6;
  final rawK12 = params['k12'];
  final k12Base = (rawK12 != null && rawK12 >= 0) ? rawK12 : 0.0;
  final rawK21 = params['k21'];
  final k21Base = (rawK21 != null && rawK21 >= 0) ? rawK21 : 0.04;

  // Allometric scaling (CL, Q ~ W^0.75; V1, V2 ~ W^1) scales all disposition
  // micro-rate constants (k10, k12, k21) identically by alloFactor (~ W^-0.25),
  // preserving the k21 > betaTarget regime across all body weights.
  final k12 = k12Base * safeAllo;
  final k21 = k21Base * safeAllo;

  if (k12Base <= 1e-12 || k21Base <= 1e-12) {
    final rawBeta = params['beta'];
    final keBase = halfLife > 0
        ? math.ln2 / halfLife
        : (params['k10'] ??
              params['k_clear'] ??
              ((rawBeta != null && rawBeta > 0) ? rawBeta : 0.01579));
    // Apparent half-life: release-limited terminal slope, no allometric
    // clearance scaling (explicit k10/k_clear remain systemic).
    final ke =
        keBase * ((halfLife > 0 && halfLifeApparent) ? 1.0 : safeAllo);
    return TwoCompartmentParams(
      f: f,
      ka: ka,
      alpha: ke,
      beta: ke,
      k21: ke,
      isOneCompDegenerate: true,
    );
  }

  final rawK10 = params['k10'];
  if (rawK10 != null && rawK10 > 0 && halfLife <= 0) {
    final k10 = rawK10 * safeAllo;
    final s = k10 + k12 + k21;
    final p = k10 * k21;
    final disc = math.sqrt(math.max(0.0, s * s - 4 * p));
    return TwoCompartmentParams(
      f: f,
      ka: ka,
      alpha: 0.5 * (s + disc),
      beta: 0.5 * (s - disc),
      k21: k21,
      isOneCompDegenerate: false,
    );
  }

  // Terminal-rate target: stated half-life first, then an explicit
  // `beta` parameter (a record that states only `beta` + `k12`/`k21`
  // must not silently fall back to the 43.9 h default), then `k_clear`.
  final rawBeta = params['beta'];
  final rawKClear = params['k_clear'];
  final betaBase = halfLife > 0
      ? math.ln2 / halfLife
      : ((rawBeta != null && rawBeta > 0)
            ? rawBeta
            : ((rawKClear != null && rawKClear > 0)
                  ? rawKClear
                  : 0.01579));
  final betaTarget =
      betaBase * ((halfLife > 0 && halfLifeApparent) ? 1.0 : safeAllo);
  if (k21 > betaTarget + 1e-9) {
    // Near-singular guard: clamp the derivation target so k10 stays
    // bounded (see betaTargetNearSingular).
    final nearSingular =
        betaTarget > kTwoCompNearSingularBetaFraction * k21;
    final betaEff = nearSingular
        ? kTwoCompNearSingularBetaFraction * k21
        : betaTarget;
    final k10 = (betaEff * (k12 + k21 - betaEff)) / (k21 - betaEff);
    final s = k10 + k12 + k21;
    final p = k10 * k21;
    final disc = math.sqrt(math.max(0.0, s * s - 4 * p));
    return TwoCompartmentParams(
      f: f,
      ka: ka,
      alpha: 0.5 * (s + disc),
      beta: 0.5 * (s - disc),
      k21: k21,
      isOneCompDegenerate: false,
      betaTargetNearSingular: nearSingular,
    );
  }

  // Physically unreachable 2-comp regime (k21 <= betaTarget): a mammillary
  // 2-compartment model strictly satisfies beta < min(k10, k21). Fall back
  // explicitly to 1-compartment at betaTarget so the stated terminal t1/2 is
  // honored instead of silently inflating half-life by several-fold.
  return TwoCompartmentParams(
    f: f,
    ka: ka,
    alpha: betaTarget,
    beta: betaTarget,
    k21: k21,
    isOneCompDegenerate: true,
    betaTargetUnreachable: true,
  );
}

double twoCompartmentAmount(
  double tau,
  double doseMg,
  TwoCompartmentParams model,
) {
  if (tau < 0 || doseMg <= 0 || model.f <= 0 || model.ka <= 0) return 0;

  if (model.isOneCompDegenerate) {
    return oneCompartmentAmount(
      tau,
      doseMg,
      OneCompartmentParams(ka: model.ka, ke: model.beta, f: model.f),
    );
  }

  final f = model.f;
  final ka = model.ka;
  final alpha = model.alpha;
  final beta = model.beta;
  final k21 = model.k21;

  const eps = 1e-8;
  final scale = doseMg * f * ka;

  final eqKaAlpha = (ka - alpha).abs() < eps;
  final eqKaBeta = (ka - beta).abs() < eps;
  final eqAlphaBeta = (alpha - beta).abs() < eps;

  if (eqKaAlpha && eqAlphaBeta) {
    final r = ka;
    final val =
        scale * math.exp(-r * tau) * (tau + 0.5 * (k21 - r) * tau * tau);
    return val > 0 ? val : 0;
  }

  if (eqKaAlpha) return _twoCompDoublePole(tau, scale, k21, ka, beta);
  if (eqKaBeta) return _twoCompDoublePole(tau, scale, k21, ka, alpha);
  if (eqAlphaBeta) return _twoCompDoublePole(tau, scale, k21, alpha, ka);

  final a = (k21 - ka) / ((alpha - ka) * (beta - ka));
  final b = (k21 - alpha) / ((ka - alpha) * (beta - alpha));
  final c = (k21 - beta) / ((ka - beta) * (alpha - beta));

  final val =
      scale *
      (a * math.exp(-ka * tau) +
          b * math.exp(-alpha * tau) +
          c * math.exp(-beta * tau));
  return val > 0 ? val : 0;
}

double _twoCompDoublePole(
  double tau,
  double scale,
  double k21,
  double r,
  double q,
) {
  final diff = q - r;
  final cDouble = (k21 - r) / diff;
  final cSingleQ = (k21 - q) / (diff * diff);
  final cSingleR = -cSingleQ;
  final val =
      scale *
      ((cDouble * tau + cSingleR) * math.exp(-r * tau) +
          cSingleQ * math.exp(-q * tau));
  return val > 0 ? val : 0;
}
