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

  factory HeartRateSample.fromJson(Map<String, dynamic> json) =>
      HeartRateSample(
        timestampH: (json['timestamp_h'] as num).toDouble(),
        bpm: (json['bpm'] as num).toDouble(),
        isResting: json['is_resting'] == true,
        restingBaselineBpm: (json['resting_baseline_bpm'] as num?)?.toDouble(),
        source: WearableProviderKind.fromId(json['source']?.toString()),
      );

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
      return intensityMet!;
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
    if (effectiveMet < minMetMask) return false;
    return timestampH >= startTimeH - 0.05 &&
        timestampH <= endTimeH + postExerciseCooldownH;
  }

  factory ExerciseActivitySample.fromJson(Map<String, dynamic> json) =>
      ExerciseActivitySample(
        startTimeH: (json['start_time_h'] as num).toDouble(),
        endTimeH: (json['end_time_h'] as num).toDouble(),
        intensityMet: (json['intensity_met'] as num?)?.toDouble(),
        steps: (json['steps'] as num?)?.toInt(),
        activeKcal: (json['active_kcal'] as num?)?.toDouble(),
        averageHrBpm: (json['average_hr_bpm'] as num?)?.toDouble(),
        activityType: json['activity_type']?.toString() ?? 'exercise',
        source: WearableProviderKind.fromId(json['source']?.toString()),
      );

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

  factory SleepSessionSample.fromJson(Map<String, dynamic> json) =>
      SleepSessionSample(
        bedTimeH: (json['bed_time_h'] as num?)?.toDouble(),
        sleepOnsetTimeH: (json['sleep_onset_time_h'] as num).toDouble(),
        wakeTimeH: (json['wake_time_h'] as num).toDouble(),
        deepSleepH: (json['deep_sleep_h'] as num?)?.toDouble(),
        remSleepH: (json['rem_sleep_h'] as num?)?.toDouble(),
        lightSleepH: (json['light_sleep_h'] as num?)?.toDouble(),
        awakeInBedH: (json['awake_in_bed_h'] as num?)?.toDouble(),
        awakenings: (json['awakenings'] as num?)?.toInt(),
        restingHrDuringSleepBpm: (json['resting_hr_during_sleep_bpm'] as num?)
            ?.toDouble(),
        source: WearableProviderKind.fromId(json['source']?.toString()),
      );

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
    this.prompted = true,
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

  /// `true` when collected on a scheduled prompt; `false` for spontaneous
  /// user-initiated notes (down-weighted during MAP fitting for MNAR protection).
  final bool prompted;
  final WearableProviderKind source;

  factory SubjectiveCheckInSample.fromJson(Map<String, dynamic> json) =>
      SubjectiveCheckInSample(
        timestampH: (json['timestamp_h'] as num).toDouble(),
        effectIntensity0To1: (json['effect_intensity_0_to_1'] as num?)
            ?.toDouble(),
        moodSigned: (json['mood_signed'] as num?)?.toDouble(),
        focusSigned: (json['focus_signed'] as num?)?.toDouble(),
        arousal0To1: (json['arousal_0_to_1'] as num?)?.toDouble(),
        prompted: json['prompted'] != false,
        source: WearableProviderKind.fromId(json['source']?.toString()),
      );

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

  /// Resolves the individual's awake resting heart-rate baseline (bpm).
  double resolveRestingHrBaselineBpm({double defaultBpm = 68.0}) {
    if (restingHrBaselineBpm != null &&
        restingHrBaselineBpm!.isFinite &&
        restingHrBaselineBpm! >= 30.0 &&
        restingHrBaselineBpm! <= 140.0) {
      return restingHrBaselineBpm!;
    }

    final taggedResting = <double>[
      for (final hr in heartRates)
        if (hr.isResting && hr.bpm.isFinite && hr.bpm >= 30.0 && hr.bpm <= 140.0)
          hr.bpm,
    ];
    if (taggedResting.isNotEmpty) {
      taggedResting.sort();
      return taggedResting[taggedResting.length ~/ 2];
    }

    final sleepHrs = <double>[
      for (final s in sleepSessions)
        if (s.restingHrDuringSleepBpm != null &&
            s.restingHrDuringSleepBpm!.isFinite &&
            s.restingHrDuringSleepBpm! >= 30.0)
          s.restingHrDuringSleepBpm! * 1.08,
    ];
    if (sleepHrs.isNotEmpty) {
      sleepHrs.sort();
      return sleepHrs[sleepHrs.length ~/ 2];
    }

    final nonExercise = <double>[
      for (final hr in heartRates)
        if (hr.bpm.isFinite &&
            hr.bpm >= 30.0 &&
            hr.bpm <= 180.0 &&
            !isExerciseConfoundedAt(hr.timestampH))
          hr.bpm,
    ];
    if (nonExercise.isNotEmpty) {
      nonExercise.sort();
      final idx = ((nonExercise.length - 1) * 0.20).round();
      return nonExercise[idx];
    }

    return defaultBpm;
  }

  /// Returns `true` when [timestampH] falls inside an active workout or its
  /// post-exercise sympathetic cooldown window, or inside an asleep interval.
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

  /// Extracts awake, exercise-deconfounded `DeltaHeartRatePoint` observations
  /// within `[startH, endH]` along with the count of excluded workout samples.
  ({List<DeltaHeartRatePoint> points, int excludedExerciseCount})
  extractCleanDeltaHeartRates({
    double? startH,
    double? endH,
    double minMetMask = 2.8,
  }) {
    final baseBpm = resolveRestingHrBaselineBpm();
    final out = <DeltaHeartRatePoint>[];
    var excludedExercise = 0;

    for (final hr in heartRates) {
      if (!hr.timestampH.isFinite || !hr.bpm.isFinite || hr.bpm < 30.0) {
        continue;
      }
      if (startH != null && hr.timestampH < startH) continue;
      if (endH != null && hr.timestampH > endH) continue;
      if (isExerciseConfoundedAt(hr.timestampH, minMetMask: minMetMask)) {
        excludedExercise++;
        continue;
      }
      if (isAsleepAt(hr.timestampH)) {
        continue;
      }
      final refBpm =
          (hr.restingBaselineBpm != null &&
              hr.restingBaselineBpm!.isFinite &&
              hr.restingBaselineBpm! >= 30.0)
          ? hr.restingBaselineBpm!
          : baseBpm;
      out.add(
        DeltaHeartRatePoint(
          timestampH: hr.timestampH,
          deltaBpm: hr.bpm - refBpm,
          rawBpm: hr.bpm,
          baselineBpm: refBpm,
        ),
      );
    }
    out.sort((a, b) => a.timestampH.compareTo(b.timestampH));
    return (points: out, excludedExerciseCount: excludedExercise);
  }

  /// Finds the primary consolidated sleep session (>= `minDurationH`, avoiding
  /// short daytime naps) whose onset falls within `[windowStartH, windowEndH]`.
  SleepSessionSample? matchConsolidatedSleepSession({
    required double windowStartH,
    required double windowEndH,
    double minDurationH = 2.5,
  }) {
    SleepSessionSample? best;
    for (final s in sleepSessions) {
      if (!s.sleepOnsetTimeH.isFinite || !s.wakeTimeH.isFinite) continue;
      if (s.totalSleepDurationH < minDurationH) continue;
      if (s.sleepOnsetTimeH < windowStartH || s.sleepOnsetTimeH > windowEndH) {
        continue;
      }
      if (best == null || s.sleepOnsetTimeH < best.sleepOnsetTimeH) {
        best = s;
      }
    }
    return best;
  }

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

  factory WearableTelemetryBundle.fromJson(Map<String, dynamic> json) =>
      WearableTelemetryBundle(
        restingHrBaselineBpm: (json['resting_hr_baseline_bpm'] as num?)
            ?.toDouble(),
        heartRates: [
          for (final item in (json['heart_rates'] as List? ?? const []))
            if (item is Map)
              HeartRateSample.fromJson(Map<String, dynamic>.from(item)),
        ],
        exercises: [
          for (final item in (json['exercises'] as List? ?? const []))
            if (item is Map)
              ExerciseActivitySample.fromJson(Map<String, dynamic>.from(item)),
        ],
        sleepSessions: [
          for (final item in (json['sleep_sessions'] as List? ?? const []))
            if (item is Map)
              SleepSessionSample.fromJson(Map<String, dynamic>.from(item)),
        ],
        checkIns: [
          for (final item in (json['check_ins'] as List? ?? const []))
            if (item is Map)
              SubjectiveCheckInSample.fromJson(Map<String, dynamic>.from(item)),
        ],
      );

  Map<String, dynamic> toJson() => {
    if (restingHrBaselineBpm != null)
      'resting_hr_baseline_bpm': restingHrBaselineBpm,
    'heart_rates': [for (final x in heartRates) x.toJson()],
    'exercises': [for (final x in exercises) x.toJson()],
    'sleep_sessions': [for (final x in sleepSessions) x.toJson()],
    'check_ins': [for (final x in checkIns) x.toJson()],
  };
}
