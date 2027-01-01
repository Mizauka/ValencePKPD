import 'dart:math' as math;

/// Identifies the upstream provider or ingestion channel for wearable and
/// behavioral telemetry samples (`spec/10` §10.11).
enum WearableProviderKind {
  manual('manual'),
  syntheticTest('synthetic_test'),
  appleHealthKit('apple_healthkit'),
  androidHealthConnect('android_health_connect'),
  garmin('garmin'),
  oura('oura'),
  fitbit('fitbit'),
  whoop('whoop'),
  csvImport('csv_import'),
  custom('custom');

  const WearableProviderKind(this.id);
  final String id;

  static WearableProviderKind fromId(String? raw) {
    if (raw == null || raw.trim().isEmpty) return WearableProviderKind.custom;
    final norm = raw.trim().toLowerCase().replaceAll('-', '_');
    for (final v in WearableProviderKind.values) {
      if (v.id == norm) return v;
    }
    return switch (norm) {
      'healthkit' || 'ios_healthkit' => WearableProviderKind.appleHealthKit,
      'healthconnect' || 'health_connect' =>
        WearableProviderKind.androidHealthConnect,
      'test' || 'mock' || 'fixture' => WearableProviderKind.syntheticTest,
      _ => WearableProviderKind.custom,
    };
  }
}

/// Physiological sanity bounds for wearable biometric ingestion (adapted from
/// GPL-3.0 Piru `SessionVitals.swift` commit `0cbcb99`).
abstract final class WearableTelemetryBounds {
  static const double minHeartRateBpm = 30.0;
  static const double maxHeartRateBpm = 220.0;
  static const double minRestingHrBpm = 35.0;
  static const double maxRestingHrBpm = 110.0;
  static const double minDeltaHrBpm = -30.0;
  static const double maxDeltaHrBpm = 90.0;
  static const double defaultHrBucketMinutes = 30.0;
  static const int defaultMaxHrPointsPerSession = 32;
  static const double minMainSleepDurationH = 3.0;
  static const double maxMainSleepDurationH = 18.0;
}

double? _tryFiniteDouble(dynamic raw) {
  if (raw is num) {
    final d = raw.toDouble();
    return d.isFinite ? d : null;
  }
  if (raw is String) {
    final parsed = double.tryParse(raw.trim());
    return (parsed != null && parsed.isFinite) ? parsed : null;
  }
  return null;
}

int? _tryInt(dynamic raw) {
  if (raw is int) return raw;
  if (raw is num && raw.isFinite) return raw.round();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

double _medianSorted(List<double> sorted) {
  final mid = sorted.length ~/ 2;
  return sorted.length.isEven
      ? 0.5 * (sorted[mid - 1] + sorted[mid])
      : sorted[mid];
}

/// One heart-rate telemetry measurement on the engine's continuous hour axis.
class HeartRateSample {
  const HeartRateSample({
    required this.timestampH,
    required this.bpm,
    this.isResting = false,
    this.restingBaselineBpm,
    this.source = WearableProviderKind.custom,
  });

  final double timestampH;
  final double bpm;
  final bool isResting;
  final double? restingBaselineBpm;
  final WearableProviderKind source;

  bool get isPhysiologicallyPlausible =>
      timestampH.isFinite &&
      bpm.isFinite &&
      bpm >= WearableTelemetryBounds.minHeartRateBpm &&
      bpm <= WearableTelemetryBounds.maxHeartRateBpm;

  /// Resilient JSON parser that returns `null` on missing/corrupted numeric
  /// fields rather than throwing [TypeError] on untrusted imports.
  static HeartRateSample? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final ts = _tryFiniteDouble(raw['timestamp_h']);
    final bpm = _tryFiniteDouble(raw['bpm']);
    if (ts == null || bpm == null) return null;
    final rawBase = _tryFiniteDouble(raw['resting_baseline_bpm']);
    final validBase =
        (rawBase != null &&
            rawBase >= WearableTelemetryBounds.minRestingHrBpm &&
            rawBase <= WearableTelemetryBounds.maxRestingHrBpm)
        ? rawBase
        : null;
    return HeartRateSample(
      timestampH: ts,
      bpm: bpm,
      isResting: raw['is_resting'] == true,
      restingBaselineBpm: validBase,
      source: WearableProviderKind.fromId(raw['source']?.toString()),
    );
  }

  factory HeartRateSample.fromJson(Map<String, dynamic> json) {
    final parsed = tryFromJson(json);
    if (parsed == null) {
      throw const FormatException('Invalid HeartRateSample JSON');
    }
    return parsed;
  }

  Map<String, dynamic> toJson() => {
    'timestamp_h': timestampH,
    'bpm': bpm,
    if (isResting) 'is_resting': true,
    if (restingBaselineBpm != null)
      'resting_baseline_bpm': restingBaselineBpm,
    'source': source.id,
  };
}

/// Physical exercise or movement interval from a wearable or fitness tracker.
///
/// Used both as contextual telemetry and to automatically mask exercise-induced
/// and post-exercise recovery tachycardia when fitting autonomic PK/PD heart
/// rate residuals in `PersonalPkMapUpdater`.
class ExerciseActivitySample {
  const ExerciseActivitySample({
    required this.startTimeH,
    required this.endTimeH,
    this.intensityMet,
    this.steps,
    this.activeKcal,
    this.averageHrBpm,
    this.activityType = 'exercise',
    this.source = WearableProviderKind.custom,
  });

  final double startTimeH;
  final double endTimeH;

  /// Metabolic equivalent of task (`MET`). If omitted, estimated from step
  /// cadence, active kcal/h, or defaults to `4.0` for tagged workouts.
  final double? intensityMet;
  final int? steps;
  final double? activeKcal;
  final double? averageHrBpm;
  final String activityType;
  final WearableProviderKind source;

  double get durationH => math.max(0.0, endTimeH - startTimeH);

  double get effectiveMet {
    if (intensityMet != null && intensityMet!.isFinite && intensityMet! > 0) {
      return intensityMet!.clamp(0.8, 25.0);
    }
    final dur = durationH;
    if (dur > 1e-3 && steps != null && steps! > 0) {
      final stepsPerMin = steps! / (dur * 60.0);
      if (stepsPerMin >= 130) return 8.0;
      if (stepsPerMin >= 95) return 4.2;
      if (stepsPerMin >= 60) return 2.8;
      return 1.8;
    }
    if (dur > 1e-3 && activeKcal != null && activeKcal! > 0) {
      final kcalPerH = activeKcal! / dur;
      return (1.0 + kcalPerH / 70.0).clamp(1.2, 14.0);
    }
    return 4.0;
  }

  /// Sympathetic / vagal heart-rate recovery cooldown after workout cessation.
  double get postExerciseCooldownH {
    final met = effectiveMet;
    if (met >= 6.0) return 0.50;
    if (met >= 3.0) return 0.25;
    return 0.0;
  }

  /// Whether a heart-rate measurement at [timestampH] is confounded by this
  /// exercise bout (`effectiveMet >= minMetMask`) or its recovery tail.
  bool masksHeartRateAt(double timestampH, {double minMetMask = 2.8}) {
    if (!startTimeH.isFinite || !endTimeH.isFinite || endTimeH < startTimeH) {
      return false;
    }
    if (effectiveMet < minMetMask) return false;
    return timestampH >= startTimeH - 0.05 &&
        timestampH <= endTimeH + postExerciseCooldownH;
  }

  static ExerciseActivitySample? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final start = _tryFiniteDouble(raw['start_time_h']);
    final end = _tryFiniteDouble(raw['end_time_h']);
    if (start == null || end == null || end < start) return null;
    final met = _tryFiniteDouble(raw['intensity_met']);
    final steps = _tryInt(raw['steps']);
    final kcal = _tryFiniteDouble(raw['active_kcal']);
    final avgHr = _tryFiniteDouble(raw['average_hr_bpm']);
    return ExerciseActivitySample(
      startTimeH: start,
      endTimeH: end,
      intensityMet: (met != null && met > 0 && met <= 30.0) ? met : null,
      steps: (steps != null && steps >= 0) ? steps : null,
      activeKcal: (kcal != null && kcal >= 0) ? kcal : null,
      averageHrBpm:
          (avgHr != null &&
              avgHr >= WearableTelemetryBounds.minHeartRateBpm &&
              avgHr <= WearableTelemetryBounds.maxHeartRateBpm)
          ? avgHr
          : null,
      activityType: raw['activity_type']?.toString() ?? 'exercise',
      source: WearableProviderKind.fromId(raw['source']?.toString()),
    );
  }

  factory ExerciseActivitySample.fromJson(Map<String, dynamic> json) {
    final parsed = tryFromJson(json);
    if (parsed == null) {
      throw const FormatException('Invalid ExerciseActivitySample JSON');
    }
    return parsed;
  }

  Map<String, dynamic> toJson() => {
    'start_time_h': startTimeH,
    'end_time_h': endTimeH,
    if (intensityMet != null) 'intensity_met': intensityMet,
    if (steps != null) 'steps': steps,
    if (activeKcal != null) 'active_kcal': activeKcal,
    if (averageHrBpm != null) 'average_hr_bpm': averageHrBpm,
    'activity_type': activityType,
    'source': source.id,
  };
}

/// Consolidated sleep episode captured by a wearable ring/watch or sleep log.
class SleepSessionSample {
  const SleepSessionSample({
    this.bedTimeH,
    required this.sleepOnsetTimeH,
    required this.wakeTimeH,
    this.deepSleepH,
    this.remSleepH,
    this.lightSleepH,
    this.awakeInBedH,
    this.awakenings,
    this.restingHrDuringSleepBpm,
    this.source = WearableProviderKind.custom,
  });

  final double? bedTimeH;
  final double sleepOnsetTimeH;
  final double wakeTimeH;
  final double? deepSleepH;
  final double? remSleepH;
  final double? lightSleepH;
  final double? awakeInBedH;
  final int? awakenings;
  final double? restingHrDuringSleepBpm;
  final WearableProviderKind source;

  double get totalSleepDurationH => math.max(0.0, wakeTimeH - sleepOnsetTimeH);

  double? get sleepLatencyH =>
      bedTimeH != null ? math.max(0.0, sleepOnsetTimeH - bedTimeH!) : null;

  double? get sleepEfficiency {
    final inBedStart = bedTimeH ?? sleepOnsetTimeH;
    final totalInBed = wakeTimeH - inBedStart;
    if (totalInBed <= 0) return null;
    final awake = math.max(0.0, awakeInBedH ?? 0.0);
    final asleep = math.max(0.0, totalSleepDurationH - awake);
    return (asleep / totalInBed).clamp(0.0, 1.0);
  }

  static SleepSessionSample? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final onset = _tryFiniteDouble(raw['sleep_onset_time_h']);
    final wake = _tryFiniteDouble(raw['wake_time_h']);
    if (onset == null || wake == null || wake <= onset) return null;
    final bed = _tryFiniteDouble(raw['bed_time_h']);
    final sleepHr = _tryFiniteDouble(raw['resting_hr_during_sleep_bpm']);
    return SleepSessionSample(
      bedTimeH: (bed != null && bed <= onset) ? bed : null,
      sleepOnsetTimeH: onset,
      wakeTimeH: wake,
      deepSleepH: _tryFiniteDouble(raw['deep_sleep_h']),
      remSleepH: _tryFiniteDouble(raw['rem_sleep_h']),
      lightSleepH: _tryFiniteDouble(raw['light_sleep_h']),
      awakeInBedH: _tryFiniteDouble(raw['awake_in_bed_h']),
      awakenings: _tryInt(raw['awakenings']),
      restingHrDuringSleepBpm:
          (sleepHr != null &&
              sleepHr >= WearableTelemetryBounds.minHeartRateBpm &&
              sleepHr <= WearableTelemetryBounds.maxRestingHrBpm)
          ? sleepHr
          : null,
      source: WearableProviderKind.fromId(raw['source']?.toString()),
    );
  }

  factory SleepSessionSample.fromJson(Map<String, dynamic> json) {
    final parsed = tryFromJson(json);
    if (parsed == null) {
      throw const FormatException('Invalid SleepSessionSample JSON');
    }
    return parsed;
  }

  Map<String, dynamic> toJson() => {
    if (bedTimeH != null) 'bed_time_h': bedTimeH,
    'sleep_onset_time_h': sleepOnsetTimeH,
    'wake_time_h': wakeTimeH,
    if (deepSleepH != null) 'deep_sleep_h': deepSleepH,
    if (remSleepH != null) 'rem_sleep_h': remSleepH,
    if (lightSleepH != null) 'light_sleep_h': lightSleepH,
    if (awakeInBedH != null) 'awake_in_bed_h': awakeInBedH,
    if (awakenings != null) 'awakenings': awakenings,
    if (restingHrDuringSleepBpm != null)
      'resting_hr_during_sleep_bpm': restingHrDuringSleepBpm,
    'source': source.id,
  };
}

/// Subjective ecological momentary assessment (EMA) / journal check-in point.
class SubjectiveCheckInSample {
  const SubjectiveCheckInSample({
    required this.timestampH,
    this.effectIntensity0To1,
    this.moodSigned,
    this.focusSigned,
    this.arousal0To1,
    this.prompted = false,
    this.source = WearableProviderKind.manual,
  });

  final double timestampH;

  /// Overall perceived drug intensity on `[0, 1]` (equivalent to `VAS / 100`).
  final double? effectIntensity0To1;

  /// Signed mood valence on `[-1, +1]`.
  final double? moodSigned;

  /// Signed focus / mental energy rating on `[-1, +1]`.
  final double? focusSigned;

  /// Perceived physical / autonomic arousal on `[0, 1]`.
  final double? arousal0To1;

  /// `true` ONLY when explicitly collected on a scheduled prompt; defaults to
  /// `false` (unprompted / spontaneous) so imported or untagged notes receive
  /// MNAR down-weighting during MAP calibration.
  final bool prompted;
  final WearableProviderKind source;

  /// Returns a sanitized copy dropping any out-of-range slider readings
  /// (`intensity`/`arousal` outside `[0, 1]`, `mood`/`focus` outside `[-1, 1]`).
  SubjectiveCheckInSample? sanitize() {
    if (!timestampH.isFinite) return null;
    double? validUnit(double? v) =>
        (v != null && v.isFinite && v >= 0.0 && v <= 1.0) ? v : null;
    double? validSigned(double? v) =>
        (v != null && v.isFinite && v >= -1.0 && v <= 1.0) ? v : null;

    final eff = validUnit(effectIntensity0To1);
    final mood = validSigned(moodSigned);
    final focus = validSigned(focusSigned);
    final arousal = validUnit(arousal0To1);
    if (eff == null && mood == null && focus == null && arousal == null) {
      return null;
    }
    return SubjectiveCheckInSample(
      timestampH: timestampH,
      effectIntensity0To1: eff,
      moodSigned: mood,
      focusSigned: focus,
      arousal0To1: arousal,
      prompted: prompted,
      source: source,
    );
  }

  static SubjectiveCheckInSample? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final ts = _tryFiniteDouble(raw['timestamp_h']);
    if (ts == null) return null;
    final candidate = SubjectiveCheckInSample(
      timestampH: ts,
      effectIntensity0To1: _tryFiniteDouble(raw['effect_intensity_0_to_1']),
      moodSigned: _tryFiniteDouble(raw['mood_signed']),
      focusSigned: _tryFiniteDouble(raw['focus_signed']),
      arousal0To1: _tryFiniteDouble(raw['arousal_0_to_1']),
      // Conservative MNAR default: missing/non-bool `prompted` is treated as
      // spontaneous (`false`), never promoted to prompted (`true`).
      prompted: raw['prompted'] == true,
      source: WearableProviderKind.fromId(raw['source']?.toString()),
    );
    return candidate.sanitize();
  }

  factory SubjectiveCheckInSample.fromJson(Map<String, dynamic> json) {
    final parsed = tryFromJson(json);
    if (parsed == null) {
      throw const FormatException('Invalid SubjectiveCheckInSample JSON');
    }
    return parsed;
  }

  Map<String, dynamic> toJson() => {
    'timestamp_h': timestampH,
    if (effectIntensity0To1 != null)
      'effect_intensity_0_to_1': effectIntensity0To1,
    if (moodSigned != null) 'mood_signed': moodSigned,
    if (focusSigned != null) 'focus_signed': focusSigned,
    if (arousal0To1 != null) 'arousal_0_to_1': arousal0To1,
    'prompted': prompted,
    'source': source.id,
  };
}

/// Exercise-deconfounded resting heart-rate deviation point (`deltaBpm`) used
/// by `PersonalPkMapUpdater`.
class DeltaHeartRatePoint {
  const DeltaHeartRatePoint({
    required this.timestampH,
    required this.deltaBpm,
    required this.rawBpm,
    required this.baselineBpm,
  });

  final double timestampH;
  final double deltaBpm;
  final double rawBpm;
  final double baselineBpm;
}

/// Provider-agnostic container bundling heart-rate, exercise, sleep, and
/// subjective check-in streams on Valence's continuous hour axis (`spec/10`
/// §10.11).
class WearableTelemetryBundle {
  const WearableTelemetryBundle({
    this.heartRates = const [],
    this.exercises = const [],
    this.sleepSessions = const [],
    this.checkIns = const [],
    this.restingHrBaselineBpm,
  });

  static const WearableTelemetryBundle empty = WearableTelemetryBundle();

  final List<HeartRateSample> heartRates;
  final List<ExerciseActivitySample> exercises;
  final List<SleepSessionSample> sleepSessions;
  final List<SubjectiveCheckInSample> checkIns;
  final double? restingHrBaselineBpm;

  bool get isEmpty =>
      heartRates.isEmpty &&
      exercises.isEmpty &&
      sleepSessions.isEmpty &&
      checkIns.isEmpty;

  /// Resolves the individual's plausible awake resting heart-rate baseline
  /// strictly inside `[35, 110]` bpm, or `null` when no reliable baseline
  /// exists (preventing corrupted or missing baselines from fabricating
  /// synthetic $\Delta\text{HR}$ residuals).
  double? tryResolveRestingHrBaselineBpm() {
    bool isPlausibleResting(double v) =>
        v.isFinite &&
        v >= WearableTelemetryBounds.minRestingHrBpm &&
        v <= WearableTelemetryBounds.maxRestingHrBpm;

    if (restingHrBaselineBpm != null &&
        isPlausibleResting(restingHrBaselineBpm!)) {
      return restingHrBaselineBpm!;
    }

    final taggedResting = <double>[
      for (final hr in heartRates)
        if (hr.isResting && isPlausibleResting(hr.bpm)) hr.bpm,
    ];
    if (taggedResting.isNotEmpty) {
      taggedResting.sort();
      return _medianSorted(taggedResting);
    }

    final sleepHrs = <double>[
      for (final s in sleepSessions)
        if (s.restingHrDuringSleepBpm != null &&
            s.restingHrDuringSleepBpm!.isFinite &&
            s.restingHrDuringSleepBpm! >=
                WearableTelemetryBounds.minHeartRateBpm &&
            s.restingHrDuringSleepBpm! <=
                WearableTelemetryBounds.maxRestingHrBpm)
          (s.restingHrDuringSleepBpm! * 1.08),
    ].where(isPlausibleResting).toList();
    if (sleepHrs.isNotEmpty) {
      sleepHrs.sort();
      return _medianSorted(sleepHrs);
    }

    final nonExercise = <double>[
      for (final hr in heartRates)
        if (hr.isPhysiologicallyPlausible &&
            !isExerciseConfoundedAt(hr.timestampH))
          hr.bpm,
    ];
    if (nonExercise.length >= 3) {
      nonExercise.sort();
      final idx = ((nonExercise.length - 1) * 0.20).round();
      final p20 = nonExercise[idx];
      if (isPlausibleResting(p20)) return p20;
    }

    return null;
  }

  /// Resolves the individual's awake resting heart-rate baseline (bpm) with
  /// optional [defaultBpm] fallback for UI display.
  double resolveRestingHrBaselineBpm({double defaultBpm = 68.0}) =>
      tryResolveRestingHrBaselineBpm() ?? defaultBpm;

  /// Returns `true` when [timestampH] falls inside an active workout or its
  /// post-exercise sympathetic cooldown window.
  bool isExerciseConfoundedAt(double timestampH, {double minMetMask = 2.8}) {
    for (final ex in exercises) {
      if (ex.masksHeartRateAt(timestampH, minMetMask: minMetMask)) {
        return true;
      }
    }
    return false;
  }

  bool isAsleepAt(double timestampH) {
    for (final s in sleepSessions) {
      if (timestampH >= s.sleepOnsetTimeH && timestampH <= s.wakeTimeH) {
        return true;
      }
    }
    return false;
  }

  /// Extracts awake, physiologically sanitized, exercise-deconfounded
  /// `DeltaHeartRatePoint` observations within `[startH, endH]`, downsampled
  /// via per-bucket median (default 30 min buckets, capped at 32 points) to
  /// reject isolated wrist-sensor spikes (`SessionVitals.swift` contract).
  ///
  /// Pass `bucketMinutes: 0` to disable time bucketing while still enforcing
  /// physiological bpm `[30, 220]`, resting `[35, 110]`, delta `[-30, +90]`,
  /// and `maxPoints` bounds.
  ({
    List<DeltaHeartRatePoint> points,
    int excludedExerciseCount,
    int rejectedArtifactCount,
  })
  extractCleanDeltaHeartRates({
    double? startH,
    double? endH,
    double minMetMask = 2.8,
    double bucketMinutes = WearableTelemetryBounds.defaultHrBucketMinutes,
    int maxPoints = WearableTelemetryBounds.defaultMaxHrPointsPerSession,
  }) {
    final baseBpm = tryResolveRestingHrBaselineBpm();
    final rawClean = <DeltaHeartRatePoint>[];
    var excludedExercise = 0;
    var rejectedArtifact = 0;

    for (final hr in heartRates) {
      if (!hr.timestampH.isFinite || !hr.bpm.isFinite) {
        rejectedArtifact++;
        continue;
      }
      if (startH != null && hr.timestampH < startH) continue;
      if (endH != null && hr.timestampH > endH) continue;
      if (!hr.isPhysiologicallyPlausible) {
        rejectedArtifact++;
        continue;
      }
      if (isExerciseConfoundedAt(hr.timestampH, minMetMask: minMetMask)) {
        excludedExercise++;
        continue;
      }
      if (isAsleepAt(hr.timestampH)) {
        continue;
      }

      double? refBpm;
      if (hr.restingBaselineBpm != null &&
          hr.restingBaselineBpm!.isFinite &&
          hr.restingBaselineBpm! >= WearableTelemetryBounds.minRestingHrBpm &&
          hr.restingBaselineBpm! <= WearableTelemetryBounds.maxRestingHrBpm) {
        refBpm = hr.restingBaselineBpm!;
      } else {
        refBpm = baseBpm;
      }
      if (refBpm == null) {
        rejectedArtifact++;
        continue;
      }

      final delta = hr.bpm - refBpm;
      if (delta < WearableTelemetryBounds.minDeltaHrBpm ||
          delta > WearableTelemetryBounds.maxDeltaHrBpm) {
        rejectedArtifact++;
        continue;
      }

      rawClean.add(
        DeltaHeartRatePoint(
          timestampH: hr.timestampH,
          deltaBpm: delta,
          rawBpm: hr.bpm,
          baselineBpm: refBpm,
        ),
      );
    }

    if (rawClean.isEmpty) {
      return (
        points: const [],
        excludedExerciseCount: excludedExercise,
        rejectedArtifactCount: rejectedArtifact,
      );
    }

    rawClean.sort((a, b) => a.timestampH.compareTo(b.timestampH));

    List<DeltaHeartRatePoint> reduced;
    if (bucketMinutes > 0) {
      final bucketH = bucketMinutes / 60.0;
      final anchor = startH ?? rawClean.first.timestampH;
      final bins = <int, List<DeltaHeartRatePoint>>{};
      for (final pt in rawClean) {
        final idx = ((pt.timestampH - anchor) / bucketH).floor();
        bins.putIfAbsent(idx, () => []).add(pt);
      }
      final sortedKeys = bins.keys.toList()..sort();
      reduced = <DeltaHeartRatePoint>[];
      for (final key in sortedKeys) {
        final items = bins[key]!;
        final deltas = [for (final p in items) p.deltaBpm]..sort();
        final raws = [for (final p in items) p.rawBpm]..sort();
        final bases = [for (final p in items) p.baselineBpm]..sort();
        var sumT = 0.0;
        for (final p in items) {
          sumT += p.timestampH;
        }
        reduced.add(
          DeltaHeartRatePoint(
            timestampH: sumT / items.length,
            deltaBpm: _medianSorted(deltas),
            rawBpm: _medianSorted(raws),
            baselineBpm: _medianSorted(bases),
          ),
        );
      }
    } else {
      reduced = rawClean;
    }

    if (maxPoints > 0 && reduced.length > maxPoints) {
      // Uniformly stride-keep across the session span rather than clipping the
      // elimination tail.
      final sampled = <DeltaHeartRatePoint>[];
      for (var k = 0; k < maxPoints; k++) {
        final idx = ((k * (reduced.length - 1)) / math.max(1, maxPoints - 1))
            .round();
        sampled.add(reduced[idx]);
      }
      reduced = sampled;
    }

    return (
      points: reduced,
      excludedExerciseCount: excludedExercise,
      rejectedArtifactCount: rejectedArtifact,
    );
  }

  /// Finds the primary consolidated main sleep episode (longest qualifying
  /// bout in `[minDurationH, maxDurationH]` avoiding short pre-bed naps) whose
  /// onset falls within `[windowStartH, windowEndH]`, skipping any sessions
  /// already claimed in [excludeIndices].
  ({int index, SleepSessionSample session})? matchPrimarySleepSession({
    required double windowStartH,
    required double windowEndH,
    double minDurationH = WearableTelemetryBounds.minMainSleepDurationH,
    double maxDurationH = WearableTelemetryBounds.maxMainSleepDurationH,
    Set<int> excludeIndices = const {},
  }) {
    int? bestIdx;
    SleepSessionSample? best;
    for (var i = 0; i < sleepSessions.length; i++) {
      if (excludeIndices.contains(i)) continue;
      final s = sleepSessions[i];
      if (!s.sleepOnsetTimeH.isFinite || !s.wakeTimeH.isFinite) continue;
      final dur = s.totalSleepDurationH;
      if (dur < minDurationH || dur > maxDurationH) continue;
      if (s.sleepOnsetTimeH < windowStartH || s.sleepOnsetTimeH > windowEndH) {
        continue;
      }
      if (best == null ||
          dur > best.totalSleepDurationH + 0.5 ||
          ((dur - best.totalSleepDurationH).abs() <= 0.5 &&
              s.sleepOnsetTimeH < best.sleepOnsetTimeH)) {
        best = s;
        bestIdx = i;
      }
    }
    if (best == null || bestIdx == null) return null;
    return (index: bestIdx, session: best);
  }

  /// Convenience wrapper returning only the matched primary [SleepSessionSample].
  SleepSessionSample? matchConsolidatedSleepSession({
    required double windowStartH,
    required double windowEndH,
    double minDurationH = WearableTelemetryBounds.minMainSleepDurationH,
  }) => matchPrimarySleepSession(
    windowStartH: windowStartH,
    windowEndH: windowEndH,
    minDurationH: minDurationH,
  )?.session;

  /// Merges two bundles and deduplicates identical timestamps across providers.
  WearableTelemetryBundle merge(WearableTelemetryBundle other) {
    List<T> dedupSort<T>(
      List<T> a,
      List<T> b,
      double Function(T) timeOf,
      String Function(T) keyOf,
    ) {
      final seen = <String>{};
      final combined = <T>[];
      for (final item in [...a, ...b]) {
        if (seen.add(keyOf(item))) combined.add(item);
      }
      combined.sort((x, y) => timeOf(x).compareTo(timeOf(y)));
      return List.unmodifiable(combined);
    }

    return WearableTelemetryBundle(
      restingHrBaselineBpm: restingHrBaselineBpm ?? other.restingHrBaselineBpm,
      heartRates: dedupSort(
        heartRates,
        other.heartRates,
        (x) => x.timestampH,
        (x) =>
            '${(x.timestampH * 3600).round()}:${(x.bpm * 10).round()}:${x.source.id}',
      ),
      exercises: dedupSort(
        exercises,
        other.exercises,
        (x) => x.startTimeH,
        (x) =>
            '${(x.startTimeH * 60).round()}:${(x.endTimeH * 60).round()}:${x.activityType}',
      ),
      sleepSessions: dedupSort(
        sleepSessions,
        other.sleepSessions,
        (x) => x.sleepOnsetTimeH,
        (x) =>
            '${(x.sleepOnsetTimeH * 60).round()}:${(x.wakeTimeH * 60).round()}',
      ),
      checkIns: dedupSort(
        checkIns,
        other.checkIns,
        (x) => x.timestampH,
        (x) =>
            '${(x.timestampH * 3600).round()}:${x.moodSigned}:${x.focusSigned}:${x.effectIntensity0To1}',
      ),
    );
  }

  /// Resilient JSON parser that safely skips malformed individual samples and
  /// clamps/rejects out-of-range biometrics without throwing [TypeError].
  factory WearableTelemetryBundle.fromJson(Map<String, dynamic> json) {
    final rawBase = _tryFiniteDouble(json['resting_hr_baseline_bpm']);
    final validBase =
        (rawBase != null &&
            rawBase >= WearableTelemetryBounds.minRestingHrBpm &&
            rawBase <= WearableTelemetryBounds.maxRestingHrBpm)
        ? rawBase
        : null;

    final hrs = <HeartRateSample>[];
    if (json['heart_rates'] is List) {
      for (final item in json['heart_rates'] as List) {
        final parsed = HeartRateSample.tryFromJson(item);
        if (parsed != null && parsed.isPhysiologicallyPlausible) {
          hrs.add(parsed);
        }
      }
    }

    final exs = <ExerciseActivitySample>[];
    if (json['exercises'] is List) {
      for (final item in json['exercises'] as List) {
        final parsed = ExerciseActivitySample.tryFromJson(item);
        if (parsed != null) exs.add(parsed);
      }
    }

    final sleeps = <SleepSessionSample>[];
    if (json['sleep_sessions'] is List) {
      for (final item in json['sleep_sessions'] as List) {
        final parsed = SleepSessionSample.tryFromJson(item);
        if (parsed != null) sleeps.add(parsed);
      }
    }

    final cis = <SubjectiveCheckInSample>[];
    if (json['check_ins'] is List) {
      for (final item in json['check_ins'] as List) {
        final parsed = SubjectiveCheckInSample.tryFromJson(item);
        if (parsed != null) cis.add(parsed);
      }
    }

    return WearableTelemetryBundle(
      restingHrBaselineBpm: validBase,
      heartRates: hrs,
      exercises: exs,
      sleepSessions: sleeps,
      checkIns: cis,
    );
  }

  Map<String, dynamic> toJson() => {
    if (restingHrBaselineBpm != null)
      'resting_hr_baseline_bpm': restingHrBaselineBpm,
    'heart_rates': [for (final x in heartRates) x.toJson()],
    'exercises': [for (final x in exercises) x.toJson()],
    'sleep_sessions': [for (final x in sleepSessions) x.toJson()],
    'check_ins': [for (final x in checkIns) x.toJson()],
  };
}
