import 'dart:math' as math;

import 'pd/sleep_and_iiv.dart';
import 'pd/tolerance.dart';
import 'physiology.dart';
import 'types.dart';
import 'wearable_telemetry.dart';

/// Convergence outcome of `PersonalPkMapUpdater` (`spec/10` §10.11).
enum PersonalPkMapStatus {
  converged('converged'),
  stalled('stalled'),
  maxIter('max_iter'),
  singular('singular'),
  noObservations('no_observations'),
  invalidObservations('invalid_observations');

  const PersonalPkMapStatus(this.id);
  final String id;
}

/// Hyperparameters and prior/likelihood scales for on-device Empirical Bayes
/// (MAP) PK/PD personalization from wearable telemetry and check-ins.
class PersonalPkMapConfig {
  const PersonalPkMapConfig({
    this.omegaCl = 0.30,
    this.omegaLag = 0.25,
    this.omegaEc50 = 0.28,
    this.omegaMoodBase = 0.30,
    this.omegaFocusBase = 0.45,
    this.sigmaHrBpm = 4.5,
    this.sigmaSleepHours = 0.75,
    this.sigmaIntensity0To1 = 0.14,
    this.sigmaMoodSigned = 0.25,
    this.sigmaFocusSigned = 0.45,
    this.spontaneousWeight = 0.35,
    this.maxAbsEta = 1.1,
    this.maxAbsBaseOffset = 0.75,
    this.minExerciseMetMask = 2.8,
    this.hrBucketMinutes = WearableTelemetryBounds.defaultHrBucketMinutes,
    this.maxHrPointsPerSession =
        WearableTelemetryBounds.defaultMaxHrPointsPerSession,
    this.maxSessions = 28,
    this.huberDeltaSigma = 3.5,
  });

  static const PersonalPkMapConfig standard = PersonalPkMapConfig();

  final double omegaCl;
  final double omegaLag;
  final double omegaEc50;
  final double omegaMoodBase;
  final double omegaFocusBase;
  final double sigmaHrBpm;
  final double sigmaSleepHours;
  final double sigmaIntensity0To1;
  final double sigmaMoodSigned;
  final double sigmaFocusSigned;

  /// Variance weight applied to unprompted (`prompted == false`) check-ins to
  /// guard against Missing-Not-At-Random (MNAR) peak-reporting bias.
  final double spontaneousWeight;
  final double maxAbsEta;
  final double maxAbsBaseOffset;
  final double minExerciseMetMask;
  final double hrBucketMinutes;
  final int maxHrPointsPerSession;
  final int maxSessions;

  /// Soft Huber damping threshold (in standardized residual $\sigma$ units) so
  /// isolated telemetry artifacts cannot hijack the Levenberg–Marquardt fit.
  final double huberDeltaSigma;
}

/// One waking-day dosing and observation window fed to `PersonalPkMapUpdater`.
class PersonalPkSessionRecord {
  const PersonalPkSessionRecord({
    required this.doses,
    required this.focalDoseTimeH,
    this.sleepProfile = const SleepHorizonProfile(),
    this.deltaHrPoints = const [],
    this.excludedExerciseHrCount = 0,
    this.rejectedArtifactHrCount = 0,
    this.observedSleepOnsetTimeH,
    this.checkIns = const [],
    this.toleranceByGroupId,
  });

  final List<DoseRecord> doses;
  final double focalDoseTimeH;
  final SleepHorizonProfile sleepProfile;
  final List<DeltaHeartRatePoint> deltaHrPoints;
  final int excludedExerciseHrCount;
  final int rejectedArtifactHrCount;
  final double? observedSleepOnsetTimeH;
  final List<SubjectiveCheckInSample> checkIns;
  final Map<String, SubstanceToleranceState>? toleranceByGroupId;
}

/// Empirical Bayes MAP posterior over `(eta_CL, eta_lag, eta_EC50)`, personal
/// baseline mood/focus offsets, and Laplace-shrunk posterior uncertainty SDs.
class PersonalPkPosterior {
  const PersonalPkPosterior({
    required this.individual,
    required this.posteriorSd,
    required this.sessionsUsed,
    required this.observationsUsed,
    required this.heartRateObservations,
    required this.excludedExerciseHrSamples,
    this.rejectedArtifactHrSamples = 0,
    required this.sleepObservations,
    required this.checkInObservations,
    required this.checkInsUsed,
    required this.objective,
    required this.status,
    required this.converged,
  });

  final IndividualRandomEffects individual;
  final InterIndividualVariabilitySpec posteriorSd;
  final int sessionsUsed;
  final int observationsUsed;
  final int heartRateObservations;
  final int excludedExerciseHrSamples;
  final int rejectedArtifactHrSamples;
  final int sleepObservations;
  final int checkInObservations;
  final int checkInsUsed;
  final double objective;
  final PersonalPkMapStatus status;
  final bool converged;

  bool get usesHeartRate => heartRateObservations > 0;
  bool get usesSleep => sleepObservations > 0;
  bool get usesCheckIns => checkInObservations > 0;
}

/// On-device damped Levenberg–Marquardt Empirical Bayes (MAP) personalization
/// engine coupling wearable heart-rate, exercise masking, sleep onset, and
/// subjective check-ins (`spec/10` §10.11; adapted from GPL-3.0 Piru
/// `PersonalPKUpdater.swift` commit `0cbcb99` with Huber outlier damping,
/// fixed-length censored sleep hinge residuals, and honest stall reporting).
class PersonalPkMapUpdater {
  const PersonalPkMapUpdater._();

  /// Smooth Huber pseudo-residual mapping `r -> sign(r) * sqrt(2 * rho_H(r))`
  /// so `0.5 * h(r)^2 == rho_H(r)` (exact quadratic for `|r| <= delta`, linear
  /// loss growth for `|r| > delta`), preserving C1 smoothness for LM Jacobians.
  static double _huberResidual(double r, double delta) {
    if (!r.isFinite) return 0.0;
    if (delta <= 0) return r;
    final a = r.abs();
    if (a <= delta) return r;
    final val = math.sqrt(math.max(0.0, 2.0 * delta * (a - 0.5 * delta)));
    return r >= 0 ? val : -val;
  }

  /// Partitions continuous multi-day [doses] and [telemetry] into waking-day
  /// [PersonalPkSessionRecord] windows (capped to the most recent
  /// [PersonalPkMapConfig.maxSessions]) while masking workouts, rejecting
  /// biometric artifacts, and preventing double-matching of sleep bouts.
  static List<PersonalPkSessionRecord> partitionSessionsFromTelemetry({
    required List<DoseRecord> doses,
    required WearableTelemetryBundle telemetry,
    SleepHorizonProfile sleepProfile = const SleepHorizonProfile(),
    PersonalPkMapConfig config = PersonalPkMapConfig.standard,
    Map<String, SubstanceToleranceState>? toleranceByGroupId,
  }) {
    if (doses.isEmpty || telemetry.isEmpty) return const [];

    final activeDoses = [
      for (final d in doses)
        if (d.doseAmount > 0 && d.route.toLowerCase() != 'patchremove') d,
    ]..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    if (activeDoses.isEmpty) return const [];

    final dayGroups = <double, List<DoseRecord>>{};
    for (final d in activeDoses) {
      final anchors = sleepProfile.resolveCycleAnchors(d.timestamp);
      dayGroups.putIfAbsent(anchors.dayStartH, () => []).add(d);
    }

    var sortedDays = dayGroups.keys.toList()..sort();
    if (config.maxSessions > 0 && sortedDays.length > config.maxSessions) {
      sortedDays = sortedDays.sublist(sortedDays.length - config.maxSessions);
    }

    final claimedSleepIndices = <int>{};
    final sessions = <PersonalPkSessionRecord>[];

    for (final dayStartH in sortedDays) {
      final dayDoses = dayGroups[dayStartH]!;
      final focalT = dayDoses.first.timestamp;
      final anchors = sleepProfile.resolveCycleAnchors(focalT);
      final dayProfile = SleepHorizonProfile(
        wakeClockHour: sleepProfile.wakeClockHour,
        habitualBedClockHour: sleepProfile.habitualBedClockHour,
        epochZeroClockHour: sleepProfile.epochZeroClockHour,
        referenceDayStartH: dayStartH,
        minSearchTimeH: sleepProfile.minSearchTimeH,
      );

      final windowDoses = [
        for (final d in activeDoses)
          if (d.timestamp >= anchors.wakeTimeH - 48.0 &&
              d.timestamp <= anchors.wakeTimeH + 24.0)
            d,
      ];

      final hrStart = math.min(anchors.wakeTimeH, focalT - 0.5);
      final hrEnd = anchors.wakeTimeH + 24.0;
      final cleanHr = telemetry.extractCleanDeltaHeartRates(
        startH: hrStart,
        endH: hrEnd,
        minMetMask: config.minExerciseMetMask,
        bucketMinutes: config.hrBucketMinutes,
        maxPoints: config.maxHrPointsPerSession,
      );

      // Select the longest consolidated main sleep bout post-dose (avoiding
      // early evening naps) and claim its index so adjacent days never double-
      // count the same night's sleep.
      final matchedSleep = telemetry.matchPrimarySleepSession(
        windowStartH: math.max(focalT + 0.25, anchors.habitualBedTimeH - 3.0),
        windowEndH: anchors.habitualBedTimeH + 14.0,
        excludeIndices: claimedSleepIndices,
      );
      if (matchedSleep != null) {
        claimedSleepIndices.add(matchedSleep.index);
      }

      final dayCheckIns = <SubjectiveCheckInSample>[];
      for (final rawCi in telemetry.checkIns) {
        final ci = rawCi.sanitize();
        if (ci != null && ci.timestampH >= hrStart && ci.timestampH <= hrEnd) {
          dayCheckIns.add(ci);
        }
      }

      if (cleanHr.points.isEmpty &&
          matchedSleep == null &&
          dayCheckIns.isEmpty &&
          cleanHr.excludedExerciseCount == 0 &&
          cleanHr.rejectedArtifactCount == 0) {
        continue;
      }

      sessions.add(
        PersonalPkSessionRecord(
          doses: windowDoses,
          focalDoseTimeH: focalT,
          sleepProfile: dayProfile,
          deltaHrPoints: cleanHr.points,
          excludedExerciseHrCount: cleanHr.excludedExerciseCount,
          rejectedArtifactHrCount: cleanHr.rejectedArtifactCount,
          observedSleepOnsetTimeH: matchedSleep?.session.sleepOnsetTimeH,
          checkIns: dayCheckIns,
          toleranceByGroupId: toleranceByGroupId,
        ),
      );
    }

    return sessions;
  }

  /// Fits individual random effects and Laplace posterior SDs directly from a
  /// provider-agnostic [WearableTelemetryBundle] and [doses].
  static PersonalPkPosterior fitFromWearableBundle({
    required List<DoseRecord> doses,
    required Map<String, DrugRecord> drugsById,
    required WearableTelemetryBundle telemetry,
    double? weightKg,
    UserPhysiology? physiology,
    SleepHorizonProfile sleepProfile = const SleepHorizonProfile(),
    SleepHorizonParams sleepParams = SleepHorizonParams.standard,
    PersonalPkMapConfig config = PersonalPkMapConfig.standard,
    Map<String, SubstanceToleranceState>? toleranceByGroupId,
  }) {
    final sessions = partitionSessionsFromTelemetry(
      doses: doses,
      telemetry: telemetry,
      sleepProfile: sleepProfile,
      config: config,
      toleranceByGroupId: toleranceByGroupId,
    );
    return fitSessions(
      sessions: sessions,
      drugsById: drugsById,
      weightKg: weightKg,
      physiology: physiology,
      sleepParams: sleepParams,
      config: config,
    );
  }

  /// Fits MAP individual random effects `(eta_CL, eta_lag, eta_EC50)`, personal
  /// Mood/Focus baseline offsets, and Laplace posterior SDs across [sessions].
  static PersonalPkPosterior fitSessions({
    required List<PersonalPkSessionRecord> sessions,
    required Map<String, DrugRecord> drugsById,
    double? weightKg,
    UserPhysiology? physiology,
    SleepHorizonParams sleepParams = SleepHorizonParams.standard,
    PersonalPkMapConfig config = PersonalPkMapConfig.standard,
  }) {
    final totalExcludedEx = sessions.fold<int>(
      0,
      (acc, s) => acc + s.excludedExerciseHrCount,
    );
    final totalRejectedArtifacts = sessions.fold<int>(
      0,
      (acc, s) => acc + s.rejectedArtifactHrCount,
    );

    PersonalPkPosterior emptyResult(PersonalPkMapStatus status) =>
        PersonalPkPosterior(
          individual: IndividualRandomEffects.population,
          posteriorSd: InterIndividualVariabilitySpec(
            omegaCl: config.omegaCl,
            omegaLag: config.omegaLag,
            omegaEc50: config.omegaEc50,
          ),
          sessionsUsed: 0,
          observationsUsed: 0,
          heartRateObservations: 0,
          excludedExerciseHrSamples: totalExcludedEx,
          rejectedArtifactHrSamples: totalRejectedArtifacts,
          sleepObservations: 0,
          checkInObservations: 0,
          checkInsUsed: 0,
          objective: 0.0,
          status: status,
          converged: false,
        );

    if (sessions.isEmpty) {
      return emptyResult(PersonalPkMapStatus.noObservations);
    }

    final ctx = _MapFitContext(
      sessions: sessions,
      drugsById: drugsById,
      weightKg: weightKg,
      physiology: physiology,
      sleepParams: sleepParams,
      config: config,
    );

    var eta0 = 0.0;
    var eta1 = 0.0;
    var eta2 = 0.0;
    var moodBase = 0.0;
    var focusBase = 0.0;

    double clampEta(double v) => v.clamp(-config.maxAbsEta, config.maxAbsEta);
    double clampBase(double v) =>
        v.clamp(-config.maxAbsBaseOffset, config.maxAbsBaseOffset);

    final initEval = _evaluateResiduals(
      eta0: eta0,
      eta1: eta1,
      eta2: eta2,
      moodBase: moodBase,
      focusBase: focusBase,
      ctx: ctx,
    );
    if (initEval.obsCount == 0) {
      return emptyResult(PersonalPkMapStatus.noObservations);
    }

    var r = initEval.residuals;
    var cost = _halfSumSquares(r);
    if (!cost.isFinite) {
      return emptyResult(PersonalPkMapStatus.invalidObservations);
    }

    ({double mood, double focus}) estimateBaseOffsets(
      double c0,
      double c1,
      double c2,
    ) {
      var sumMoodW = 0.0;
      var sumMoodDiff = 0.0;
      var nMood = 0;
      var sumFocusW = 0.0;
      var sumFocusDiff = 0.0;
      var nFocus = 0;
      final ind = IndividualRandomEffects(
        etaCl: c0,
        etaLag: c1,
        etaEc50: c2,
      );

      for (final s in ctx.sessions) {
        final ciPts = <SubjectiveCheckInSample>[];
        for (final rawCi in s.checkIns) {
          final ci = rawCi.sanitize();
          if (ci != null && (ci.moodSigned != null || ci.focusSigned != null)) {
            ciPts.add(ci);
          }
        }
        if (ciPts.isEmpty) continue;
        final anchors = s.sleepProfile.resolveCycleAnchors(s.focalDoseTimeH);
        var maxCiT = anchors.habitualBedTimeH;
        for (final ci in ciPts) {
          if (ci.timestampH + 1.0 > maxCiT) maxCiT = ci.timestampH + 1.0;
        }
        final tl = simulateAutonomicAndSleepTimeline(
          doses: s.doses,
          drugsById: ctx.drugsById,
          weightKg: ctx.weightKg,
          physiology: ctx.physiology,
          individual: ind,
          toleranceByGroupId: s.toleranceByGroupId,
          gridStartH: math.min(anchors.wakeTimeH - 1.0, s.focalDoseTimeH - 1.0),
          gridEndH: maxCiT,
          stepH: 0.25,
        );
        for (final ci in ciPts) {
          final w = ci.prompted ? 1.0 : config.spontaneousWeight;
          if (ci.moodSigned != null) {
            final pred = _interpUniform(tl.timeH, tl.moodDrive, ci.timestampH);
            sumMoodDiff += w * (ci.moodSigned! - pred);
            sumMoodW += w;
            nMood++;
          }
          if (ci.focusSigned != null) {
            final pred = _interpUniform(tl.timeH, tl.focusDrive, ci.timestampH);
            sumFocusDiff += w * (ci.focusSigned! - pred);
            sumFocusW += w;
            nFocus++;
          }
        }
      }

      double mOffset = 0.0;
      if (nMood >= 2) {
        final s2 = config.sigmaMoodSigned * config.sigmaMoodSigned;
        final o2 = config.omegaMoodBase * config.omegaMoodBase;
        mOffset = clampBase((sumMoodDiff / s2) / (1.0 / o2 + sumMoodW / s2));
      }
      double fOffset = 0.0;
      if (nFocus >= 2) {
        final s2 = config.sigmaFocusSigned * config.sigmaFocusSigned;
        final o2 = config.omegaFocusBase * config.omegaFocusBase;
        fOffset = clampBase((sumFocusDiff / s2) / (1.0 / o2 + sumFocusW / s2));
      }
      return (mood: mOffset, focus: fOffset);
    }

    var converged = false;
    var status = PersonalPkMapStatus.maxIter;

    for (var pass = 0; pass < 2; pass++) {
      var lambda = 0.05;
      r = _evaluateResiduals(
        eta0: eta0,
        eta1: eta1,
        eta2: eta2,
        moodBase: moodBase,
        focusBase: focusBase,
        ctx: ctx,
      ).residuals;
      cost = _halfSumSquares(r);
      converged = false;
      status = PersonalPkMapStatus.maxIter;

      for (var iter = 0; iter < 25; iter++) {
        final jac = _computeJacobianAndJtJ(
          eta0: eta0,
          eta1: eta1,
          eta2: eta2,
          r: r,
          moodBase: moodBase,
          focusBase: focusBase,
          ctx: ctx,
        );
        final gradNorm = math.sqrt(
          jac.g[0] * jac.g[0] + jac.g[1] * jac.g[1] + jac.g[2] * jac.g[2],
        );
        if (gradNorm.isFinite && gradNorm < 1e-3) {
          converged = true;
          status = PersonalPkMapStatus.converged;
          break;
        }
        final hMat = [
          [jac.jtj[0][0] + lambda, jac.jtj[0][1], jac.jtj[0][2]],
          [jac.jtj[1][0], jac.jtj[1][1] + lambda, jac.jtj[1][2]],
          [jac.jtj[2][0], jac.jtj[2][1], jac.jtj[2][2] + lambda],
        ];
        final hInv = _invert3x3(hMat);
        if (hInv == null) {
          status = PersonalPkMapStatus.singular;
          converged = false;
          break;
        }
        final g = jac.g;
        final d0 = -(hInv[0][0] * g[0] + hInv[0][1] * g[1] + hInv[0][2] * g[2]);
        final d1 = -(hInv[1][0] * g[0] + hInv[1][1] * g[1] + hInv[1][2] * g[2]);
        final d2 = -(hInv[2][0] * g[0] + hInv[2][1] * g[1] + hInv[2][2] * g[2]);

        final c0 = clampEta(eta0 + d0);
        final c1 = clampEta(eta1 + d1);
        final c2 = clampEta(eta2 + d2);
        final rCand = _evaluateResiduals(
          eta0: c0,
          eta1: c1,
          eta2: c2,
          moodBase: moodBase,
          focusBase: focusBase,
          ctx: ctx,
        ).residuals;
        final costCand = _halfSumSquares(rCand);

        if (costCand.isFinite && costCand < cost) {
          final actualStep = math.sqrt(
            (c0 - eta0) * (c0 - eta0) +
                (c1 - eta1) * (c1 - eta1) +
                (c2 - eta2) * (c2 - eta2),
          );
          final relDrop = (cost - costCand) / math.max(1.0, cost);
          eta0 = c0;
          eta1 = c1;
          eta2 = c2;
          r = rCand;
          cost = costCand;
          lambda = math.max(1e-4, lambda * 0.4);
          if (actualStep < 2e-3 || relDrop < 1e-4) {
            converged = true;
            status = PersonalPkMapStatus.converged;
            break;
          }
        } else {
          lambda = math.min(100.0, lambda * 3.0);
          if (lambda >= 99.9) {
            // Honest convergence status: damping hit ceiling without finding a
            // descent step (plateau, bound, or non-finite region). Report
            // converged only if gradient is genuinely small at an interior point.
            final atBound =
                eta0.abs() >= config.maxAbsEta - 1e-6 ||
                eta1.abs() >= config.maxAbsEta - 1e-6 ||
                eta2.abs() >= config.maxAbsEta - 1e-6;
            if (!atBound && gradNorm.isFinite && gradNorm < 5e-2) {
              converged = true;
              status = PersonalPkMapStatus.converged;
            } else {
              converged = false;
              status = PersonalPkMapStatus.stalled;
            }
            break;
          }
        }
      }

      final nextBase = estimateBaseOffsets(eta0, eta1, eta2);
      final baseShift = math.sqrt(
        (nextBase.mood - moodBase) * (nextBase.mood - moodBase) +
            (nextBase.focus - focusBase) * (nextBase.focus - focusBase),
      );
      moodBase = nextBase.mood;
      focusBase = nextBase.focus;
      if (baseShift < 0.02 && converged) break;
    }

    final finalEval = _evaluateResiduals(
      eta0: eta0,
      eta1: eta1,
      eta2: eta2,
      moodBase: moodBase,
      focusBase: focusBase,
      ctx: ctx,
    );
    final finalJac = _computeJacobianAndJtJ(
      eta0: eta0,
      eta1: eta1,
      eta2: eta2,
      r: finalEval.residuals,
      moodBase: moodBase,
      focusBase: focusBase,
      ctx: ctx,
    );
    final priorCov = [
      [config.omegaCl * config.omegaCl, 0.0, 0.0],
      [0.0, config.omegaLag * config.omegaLag, 0.0],
      [0.0, 0.0, config.omegaEc50 * config.omegaEc50],
    ];
    final cov = _invert3x3(finalJac.jtj) ?? priorCov;

    return PersonalPkPosterior(
      individual: IndividualRandomEffects(
        etaCl: eta0,
        etaLag: eta1,
        etaEc50: eta2,
        etaMoodBase: moodBase,
        etaFocusBase: focusBase,
      ),
      posteriorSd: InterIndividualVariabilitySpec(
        omegaCl: math.min(config.omegaCl, math.sqrt(math.max(1e-6, cov[0][0]))),
        omegaLag: math.min(
          config.omegaLag,
          math.sqrt(math.max(1e-6, cov[1][1])),
        ),
        omegaEc50: math.min(
          config.omegaEc50,
          math.sqrt(math.max(1e-6, cov[2][2])),
        ),
      ),
      sessionsUsed: finalEval.sessionsUsed,
      observationsUsed: finalEval.obsCount,
      heartRateObservations: finalEval.hrObs,
      excludedExerciseHrSamples: totalExcludedEx,
      rejectedArtifactHrSamples: totalRejectedArtifacts,
      sleepObservations: finalEval.sleepObs,
      checkInObservations: finalEval.checkInObs,
      checkInsUsed: finalEval.checkInsUsed,
      objective: _halfSumSquares(finalEval.residuals),
      status: status,
      converged: converged,
    );
  }

  static double _halfSumSquares(List<double> r) {
    var s = 0.0;
    for (final v in r) {
      s += 0.5 * v * v;
    }
    return s;
  }

  static ({List<List<double>> jtj, List<double> g}) _computeJacobianAndJtJ({
    required double eta0,
    required double eta1,
    required double eta2,
    required List<double> r,
    required double moodBase,
    required double focusBase,
    required _MapFitContext ctx,
    double eps = 1e-3,
  }) {
    final cols = <List<double>>[];
    for (var k = 0; k < 3; k++) {
      final p0 = k == 0 ? eta0 + eps : eta0;
      final p1 = k == 1 ? eta1 + eps : eta1;
      final p2 = k == 2 ? eta2 + eps : eta2;
      final m0 = k == 0 ? eta0 - eps : eta0;
      final m1 = k == 1 ? eta1 - eps : eta1;
      final m2 = k == 2 ? eta2 - eps : eta2;

      final rp = _evaluateResiduals(
        eta0: p0,
        eta1: p1,
        eta2: p2,
        moodBase: moodBase,
        focusBase: focusBase,
        ctx: ctx,
      ).residuals;
      final rm = _evaluateResiduals(
        eta0: m0,
        eta1: m1,
        eta2: m2,
        moodBase: moodBase,
        focusBase: focusBase,
        ctx: ctx,
      ).residuals;
      final count = math.min(r.length, math.min(rp.length, rm.length));
      cols.add([
        for (var i = 0; i < count; i++) (rp[i] - rm[i]) / (2.0 * eps),
      ]);
    }

    final jtj = List.generate(3, (_) => List<double>.filled(3, 0.0));
    final g = List<double>.filled(3, 0.0);
    for (var a = 0; a < 3; a++) {
      final count = math.min(r.length, cols[a].length);
      for (var i = 0; i < count; i++) {
        g[a] += cols[a][i] * r[i];
      }
      for (var b = 0; b < 3; b++) {
        final bCount = math.min(count, cols[b].length);
        var s = 0.0;
        for (var i = 0; i < bCount; i++) {
          s += cols[a][i] * cols[b][i];
        }
        jtj[a][b] = s;
      }
    }
    return (jtj: jtj, g: g);
  }

  static ({
    List<double> residuals,
    int sessionsUsed,
    int obsCount,
    int hrObs,
    int sleepObs,
    int checkInObs,
    int checkInsUsed,
  })
  _evaluateResiduals({
    required double eta0,
    required double eta1,
    required double eta2,
    required double moodBase,
    required double focusBase,
    required _MapFitContext ctx,
  }) {
    final config = ctx.config;
    final res = <double>[
      eta0 / config.omegaCl,
      eta1 / config.omegaLag,
      eta2 / config.omegaEc50,
    ];
    var sessionsUsed = 0;
    var obsCount = 0;
    var hrObs = 0;
    var sleepObs = 0;
    var checkInObs = 0;
    var checkInsUsed = 0;

    final ind = IndividualRandomEffects(
      etaCl: eta0,
      etaLag: eta1,
      etaEc50: eta2,
      etaMoodBase: moodBase,
      etaFocusBase: focusBase,
    );

    for (final s in ctx.sessions) {
      final hrPts = [
        for (final pt in s.deltaHrPoints)
          if (pt.timestampH.isFinite &&
              pt.deltaBpm.isFinite &&
              pt.deltaBpm >= WearableTelemetryBounds.minDeltaHrBpm &&
              pt.deltaBpm <= WearableTelemetryBounds.maxDeltaHrBpm)
            pt,
      ];
      final ciPts = <SubjectiveCheckInSample>[];
      for (final rawCi in s.checkIns) {
        final ci = rawCi.sanitize();
        if (ci != null) ciPts.add(ci);
      }
      final obsSleep =
          (s.observedSleepOnsetTimeH != null &&
              s.observedSleepOnsetTimeH!.isFinite)
          ? s.observedSleepOnsetTimeH
          : null;
      if (hrPts.isEmpty && ciPts.isEmpty && obsSleep == null) continue;

      final anchors = s.sleepProfile.resolveCycleAnchors(s.focalDoseTimeH);
      final gridStart = math.min(
        anchors.wakeTimeH - 1.0,
        s.focalDoseTimeH - 1.0,
      );
      var gridEnd = anchors.habitualBedTimeH + 14.0;
      for (final pt in hrPts) {
        if (pt.timestampH + 1.0 > gridEnd) gridEnd = pt.timestampH + 1.0;
      }
      for (final ci in ciPts) {
        if (ci.timestampH + 1.0 > gridEnd) gridEnd = ci.timestampH + 1.0;
      }
      if (obsSleep != null) {
        final sleepReach =
            obsSleep + ctx.sleepParams.minConsolidatedHours + 3.0;
        if (sleepReach > gridEnd) gridEnd = sleepReach;
      }
      gridEnd = math.min(gridStart + 54.0, gridEnd);

      final tl = simulateAutonomicAndSleepTimeline(
        doses: s.doses,
        drugsById: ctx.drugsById,
        weightKg: ctx.weightKg,
        physiology: ctx.physiology,
        individual: ind,
        toleranceByGroupId: s.toleranceByGroupId,
        gridStartH: gridStart,
        gridEndH: gridEnd,
        stepH: 0.25,
      );
      if (tl.timeH.isEmpty) continue;

      final prevSessionObs = obsCount;

      if (hrPts.isNotEmpty) {
        final densityScale = math.min(1.0, math.sqrt(4.0 / hrPts.length));
        for (final pt in hrPts) {
          final pred = _interpUniform(tl.timeH, tl.deltaHrBpm, pt.timestampH);
          final rawStd = (pred - pt.deltaBpm) / config.sigmaHrBpm;
          res.add(_huberResidual(rawStd, config.huberDeltaSigma) * densityScale);
          obsCount++;
          hrObs++;
        }
      }

      if (obsSleep != null) {
        final sh = SleepHorizonEngine.compute(
          timeline: tl,
          profile: s.sleepProfile,
          params: ctx.sleepParams,
          focalDoseTimeH: s.focalDoseTimeH,
        );
        // Never drop the residual row on censoring: dropping rows creates an
        // artificial incentive for LM to push etaCl into the censored zone and
        // misaligns finite-difference Jacobian rows. Emit a fixed-position
        // censored lower-bound hinge residual when sh.censored == true.
        final rawSleepStd = sh.censored
            ? math.max(0.0, sh.onsetTimeH - obsSleep) / config.sigmaSleepHours
            : (sh.onsetTimeH - obsSleep) / config.sigmaSleepHours;
        res.add(_huberResidual(rawSleepStd, config.huberDeltaSigma));
        obsCount++;
        sleepObs++;
      }

      for (final ci in ciPts) {
        final w = ci.prompted ? 1.0 : math.sqrt(config.spontaneousWeight);
        final prevCi = checkInObs;

        if (ci.moodSigned != null) {
          final pred = _interpUniform(tl.timeH, tl.moodDrive, ci.timestampH);
          final rawStd = (pred - ci.moodSigned!) / config.sigmaMoodSigned;
          res.add(_huberResidual(rawStd, config.huberDeltaSigma) * w);
          obsCount++;
          checkInObs++;
        } else if (ci.effectIntensity0To1 != null) {
          final pred = _interpUniform(
            tl.timeH,
            tl.effectIntensity,
            ci.timestampH,
          );
          final rawStd =
              (pred - ci.effectIntensity0To1!) / config.sigmaIntensity0To1;
          res.add(_huberResidual(rawStd, config.huberDeltaSigma) * w);
          obsCount++;
          checkInObs++;
        }

        if (ci.focusSigned != null) {
          final pred = _interpUniform(tl.timeH, tl.focusDrive, ci.timestampH);
          final rawStd = (pred - ci.focusSigned!) / config.sigmaFocusSigned;
          res.add(_huberResidual(rawStd, config.huberDeltaSigma) * w);
          obsCount++;
          checkInObs++;
        } else if (ci.arousal0To1 != null) {
          final pred = _interpUniform(
            tl.timeH,
            tl.autonomicWake,
            ci.timestampH,
          ).clamp(0.0, 1.0);
          final rawStd = (pred - ci.arousal0To1!) / config.sigmaIntensity0To1;
          res.add(_huberResidual(rawStd, config.huberDeltaSigma) * w);
          obsCount++;
          checkInObs++;
        }

        if (checkInObs > prevCi) {
          checkInsUsed++;
        }
      }

      if (obsCount > prevSessionObs) {
        sessionsUsed++;
      }
    }

    return (
      residuals: res,
      sessionsUsed: sessionsUsed,
      obsCount: obsCount,
      hrObs: hrObs,
      sleepObs: sleepObs,
      checkInObs: checkInObs,
      checkInsUsed: checkInsUsed,
    );
  }

  static double _interpUniform(List<double> t, List<double> y, double query) {
    if (t.length < 2 || y.length != t.length) {
      return y.isNotEmpty ? y.first : 0.0;
    }
    if (query <= t.first) return y.first;
    if (query >= t.last) return y.last;
    final dt = t[1] - t[0];
    final idx = (query - t.first) / math.max(dt, 1e-12);
    final i0 = idx.floor().clamp(0, t.length - 2);
    final f = (idx - i0).clamp(0.0, 1.0);
    return y[i0] * (1.0 - f) + y[i0 + 1] * f;
  }

  static List<List<double>>? _invert3x3(List<List<double>> m) {
    final a = m[0][0], b = m[0][1], c = m[0][2];
    final d = m[1][0], e = m[1][1], f = m[1][2];
    final g = m[2][0], h = m[2][1], i = m[2][2];
    final ca = e * i - f * h;
    final cb = -(d * i - f * g);
    final cc = d * h - e * g;
    final cd = -(b * i - c * h);
    final ce = a * i - c * g;
    final cf = -(a * h - b * g);
    final cg = b * f - c * e;
    final ch = -(a * f - c * d);
    final ci = a * e - b * d;
    final det = a * ca + b * cb + c * cc;
    if (!det.isFinite || det.abs() <= 1e-12) return null;
    return [
      [ca / det, cd / det, cg / det],
      [cb / det, ce / det, ch / det],
      [cc / det, cf / det, ci / det],
    ];
  }
}

class _MapFitContext {
  const _MapFitContext({
    required this.sessions,
    required this.drugsById,
    required this.weightKg,
    required this.physiology,
    required this.sleepParams,
    required this.config,
  });

  final List<PersonalPkSessionRecord> sessions;
  final Map<String, DrugRecord> drugsById;
  final double? weightKg;
  final UserPhysiology? physiology;
  final SleepHorizonParams sleepParams;
  final PersonalPkMapConfig config;
}
