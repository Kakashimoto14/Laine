import 'dart:math' as math;

/// Inverse standard normal CDF (Acklam's rational approximation).
double zq(double p) {
  const a = [-39.6968302866538, 220.946098424521, -275.928510446969, 138.357751867269, -30.6647980661472, 2.50662827745924];
  const b = [-54.4760987982241, 161.585836858041, -155.698979859887, 66.8013118877197, -13.2806815528857];
  const c = [-0.00778489400243029, -0.322396458041136, -2.40075827716184, -2.54973253934373, 4.37466414146497, 2.93816398269878];
  const d = [0.00778469570904146, 0.32246712907004, 2.445134137143, 3.75440866190742];
  const pl = 0.02425;
  if (p < pl) {
    final q = math.sqrt(-2 * math.log(p));
    return (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) /
        ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1);
  }
  if (p > 1 - pl) return -zq(1 - p);
  final q = p - 0.5;
  final r = q * q;
  return (((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r + a[5]) * q /
      (((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r + 1);
}

/// Student-t quantile via the Cornish-Fisher expansion (accurate enough for df >= 3).
double tq(double p, double df) {
  final z = zq(p);
  return z +
      (math.pow(z, 3) + z) / (4 * df) +
      (5 * math.pow(z, 5) + 16 * math.pow(z, 3) + 3 * z) / (96 * df * df);
}

double median(Iterable<num> xs) {
  final s = xs.map((x) => x.toDouble()).toList()..sort();
  if (s.isEmpty) return double.nan;
  final m = s.length >> 1;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

/// Sample standard deviation (n − 1).
double sampleSd(List<int> xs) {
  if (xs.length < 2) return 0;
  final m = xs.reduce((a, b) => a + b) / xs.length;
  final ss = xs.fold<double>(0, (s, x) => s + (x - m) * (x - m));
  return math.sqrt(ss / (xs.length - 1));
}

/// JavaScript-compatible rounding (half up), so the Dart port matches the verified prototype exactly.
int jsRound(double x) => (x + 0.5).floor();

/// Student-t cumulative probability, by Simpson integration of cos^(df-1) after x = √df·tan(a).
double tCdf(double x, double df) {
  if (x < 0) return 1 - tCdf(-x, df);
  double area(double to) {
    const n = 120;
    final h = to / n;
    var sum = 0.0;
    for (var i = 0; i <= n; i++) {
      // The clamp keeps the last point (a hair past π/2) from turning into NaN.
      final y = math.pow(math.max(0.0, math.cos(i * h)), df - 1).toDouble();
      sum += y * (i == 0 || i == n ? 1 : (i.isOdd ? 4 : 2));
    }
    return sum * h / 3;
  }

  return 0.5 + 0.5 * area(math.atan(x / math.sqrt(df))) / area(math.pi / 2);
}
