import 'dart:math' as math;

class OneCompartmentParams {
  const OneCompartmentParams({
    required this.ka,
    required this.ke,
    required this.f,
  });

  final double ka;
  final double ke;
  final double f;
}

OneCompartmentParams createOneCompartment(Map<String, double> params) {
  final halfLife = params['half_life'] ?? 0;
  final rawKa = params['ka'];
  final ka = (rawKa != null && rawKa > 0) ? rawKa : 0.32;
  final rawBio = params['bioavailability'];
  final f = (rawBio != null && rawBio > 0) ? rawBio : 1.0;
  final rawKc = params['k_clear'];
  final ke = halfLife > 0
      ? math.ln2 / halfLife
      : ((rawKc != null && rawKc > 0) ? rawKc : 0.41);

  return OneCompartmentParams(ka: ka, ke: ke, f: f);
}

double oneCompartmentAmount(
  double tau,
  double doseMg,
  OneCompartmentParams model,
) {
  if (tau < 0 || doseMg <= 0 || model.f <= 0 || model.ka <= 0) return 0;
  final ka = model.ka;
  final ke = model.ke;
  final f = model.f;

  if ((ka - ke).abs() < 1e-9) {
    return math.max(0.0, doseMg * f * ka * tau * math.exp(-ke * tau));
  }
  final val =
      ((doseMg * f * ka) / (ka - ke)) *
      (math.exp(-ke * tau) - math.exp(-ka * tau));
  return val > 0 ? val : 0;
}
