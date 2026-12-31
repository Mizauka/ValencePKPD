import 'dart:math' as math;

double _sinh(double x) => (math.exp(x) - math.exp(-x)) / 2.0;

double allometricClearanceFactor(double weightKg, [double refWeightKg = 70.0]) {
  final safeWeight = math.max(
    1.0,
    weightKg.isFinite && weightKg > 0 ? weightKg : refWeightKg,
  );
  return math.pow(safeWeight / refWeightKg, -0.25).toDouble();
}

double stableBatemanKernel(double k1, double k3, double tau) {
  final halfDiffTau = ((k3 - k1).abs() * tau) / 2.0;
  if (halfDiffTau > 1.0) {
    return (math.exp(-k1 * tau) - math.exp(-k3 * tau)) / (k1 - k3);
  }
  final sincH = halfDiffTau == 0.0 ? 1.0 : _sinh(halfDiffTau) / halfDiffTau;
  return -tau * math.exp(-((k1 + k3) / 2.0) * tau) * sincH;
}

double stable2StepAmount(
  double tau,
  double doseMg,
  double f,
  double k1,
  double k3,
) {
  if (tau < 0 || doseMg <= 0 || f <= 0 || k1 <= 0) return 0;
  final val = -doseMg * f * k1 * stableBatemanKernel(k1, k3, tau);
  return val > 0 ? val : 0;
}

double stable3StepKernel(double k1, double k2, double k3, double tau) {
  var a = k1;
  var b = k2;
  var c = k3;
  if (a > b) {
    final t = a;
    a = b;
    b = t;
  }
  if (b > c) {
    final t = b;
    b = c;
    c = t;
  }
  if (a > b) {
    final t = a;
    a = b;
    b = t;
  }

  if ((c - a) * tau >= 0.5) {
    return (stableBatemanKernel(b, c, tau) - stableBatemanKernel(a, b, tau)) /
        (c - a);
  }

  final mean = (a + b + c) / 3.0;
  final da = (mean - a) * tau;
  final db = (mean - b) * tau;
  final dc = (mean - c) * tau;

  double m = 1.0;
  double f = 1.0;
  double g = 1.0;
  double fact = 2.0;
  double sum = 0.5;
  for (var k = 1; k < 20; k++) {
    m *= da;
    f = m + db * f;
    g = f + dc * g;
    fact *= k + 2;
    sum += g / fact;
  }
  return tau * tau * math.exp(-mean * tau) * sum;
}

double stable3StepAmount(
  double tau,
  double doseMg,
  double f,
  double k1,
  double k2,
  double k3,
) {
  if (tau < 0 || doseMg <= 0 || f <= 0 || k1 <= 0) return 0;
  if (k2 <= 0) {
    return stable2StepAmount(tau, doseMg, f, k1, k3);
  }
  final val = doseMg * f * k1 * k2 * stable3StepKernel(k1, k2, k3, tau);
  return val > 0 ? val : 0;
}

double solveKaFromTmax(double ke, double tmaxH) {
  if (!ke.isFinite || ke <= 0) return 0.5;
  if (!tmaxH.isFinite || tmaxH <= 0) return 50.0;

  final confluentTmax = 1.0 / ke;
  if ((tmaxH - confluentTmax).abs() < 1e-4) {
    return ke;
  }

  if (tmaxH < confluentTmax) {
    var lo = ke + 1e-12;
    var hi = math.max(ke * 2.0, 50.0);
    while (math.log(hi / ke) / (hi - ke) > tmaxH && hi < 1e6) {
      hi *= 2.0;
    }
    for (var i = 0; i < 80; i++) {
      final mid = 0.5 * (lo + hi);
      final val = math.log(mid / ke) / (mid - ke);
      if (val > tmaxH) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return 0.5 * (lo + hi);
  }

  var lo = math.min(1e-4, ke * 0.5);
  final hiInit = ke - math.min(1e-12, ke * 1e-6);
  var hi = math.max(lo * 2.0, hiInit);
  while (lo > 1e-10 && math.log(lo / ke) / (lo - ke) < tmaxH) {
    lo *= 0.5;
  }
  for (var i = 0; i < 80; i++) {
    final mid = 0.5 * (lo + hi);
    final val = math.log(mid / ke) / (mid - ke);
    if (val > tmaxH) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return 0.5 * (lo + hi);
}
