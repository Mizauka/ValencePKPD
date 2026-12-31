import 'dart:convert';

import 'physiology.dart';
import 'types.dart';
import 'uuid.dart';

/// Canonical pure-Dart user biometric & calibration profile shared between
/// [ValenceEngine] and application persistence envelopes.
///
/// Centralizes both v2 flat JSON serialization and legacy v1 WASM
/// double-encoded `calibration` JSON migration in a single schema.
class ValenceUserData {
  ValenceUserData({
    this.weightKg = 60.0,
    UserPhysiology? physiology,
    this.calibrationModel = CalibrationModelType.ratio,
    this.labResults = const [],
  }) : physiology = physiology != null
           ? ((physiology.weightKg - weightKg).abs() > 1e-9
                 ? physiology.copyWith(weightKg: weightKg)
                 : physiology)
           : UserPhysiology.fromWeight(weightKg);

  final double weightKg;
  final UserPhysiology physiology;
  final CalibrationModelType calibrationModel;
  final List<LabResult> labResults;

  Map<String, dynamic> toJson() => {
    'weight_kg': weightKg,
    if (physiology.hasExtendedProfile) 'physiology': physiology.toJson(),
    'calib_model': calibrationModel.id,
    'lab_results': labResults.map((l) => l.toJson()).toList(),
  };

  String encodeJsonString() =>
      const JsonEncoder.withIndent('  ').convert(toJson());

  static LabResult _parseLabEntry(Map<String, dynamic> m) {
    final rawId = m['id']?.toString() ?? '';
    return LabResult(
      id: rawId.isNotEmpty ? rawId : generateUuid(),
      timeH: (m['time_h'] as num?)?.toDouble() ?? 0.0,
      concValue: (m['conc_value'] as num?)?.toDouble() ?? 0.0,
      unit: m['unit']?.toString().isNotEmpty == true
          ? m['unit'].toString()
          : 'pg/mL',
      groupId: m['group_id']?.toString() ?? '',
    );
  }

  /// Parses either the canonical v2 flat format or legacy v1 WASM nested
  /// `calibration` string format.
  factory ValenceUserData.fromJson(
    Map<String, dynamic> parsed, {
    double fallbackWeightKg = 60.0,
    UserPhysiology? fallbackPhysiology,
    CalibrationModelType fallbackModel = CalibrationModelType.ratio,
  }) {
    final w = (parsed['weight_kg'] as num?)?.toDouble();
    final weightKg = (w != null && w.isFinite && w > 0)
        ? w
        : (fallbackPhysiology?.safeWeightKg ?? fallbackWeightKg);

    UserPhysiology physiology =
        fallbackPhysiology?.copyWith(weightKg: weightKg) ??
        UserPhysiology.fromWeight(weightKg);
    if (parsed['physiology'] is Map) {
      physiology = UserPhysiology.fromJson(
        Map<String, dynamic>.from(parsed['physiology'] as Map),
        fallbackWeightKg: weightKg,
      ).copyWith(weightKg: weightKg);
    }

    var model = fallbackModel;
    final rawModel = parsed['calib_model']?.toString();
    if (rawModel == 'ou-kalman' || rawModel == 'ratio') {
      model = CalibrationModelType.fromId(rawModel);
    }

    final labs = <LabResult>[];
    if (parsed['lab_results'] is List) {
      for (final item in parsed['lab_results'] as List) {
        if (item is Map) {
          labs.add(_parseLabEntry(Map<String, dynamic>.from(item)));
        }
      }
      return ValenceUserData(
        weightKg: weightKg,
        physiology: physiology,
        calibrationModel: model,
        labResults: labs,
      );
    }

    // Legacy v1 WASM user.json format (double-encoded JSON inside `calibration`)
    if (parsed['calibration'] is String &&
        (parsed['calibration'] as String).isNotEmpty) {
      try {
        final calibDecoded = jsonDecode(parsed['calibration'] as String);
        if (calibDecoded is Map) {
          final calib = Map<String, dynamic>.from(calibDecoded);
          final legacyModel = calib['model']?.toString();
          if (legacyModel == 'ou-kalman' || legacyModel == 'ratio') {
            model = CalibrationModelType.fromId(legacyModel);
          }
          if (calib['lab_results_json'] is String &&
              (calib['lab_results_json'] as String).isNotEmpty) {
            final rawLabs = jsonDecode(calib['lab_results_json'] as String);
            if (rawLabs is List) {
              for (final item in rawLabs) {
                if (item is Map) {
                  labs.add(_parseLabEntry(Map<String, dynamic>.from(item)));
                }
              }
            }
          }
        }
      } catch (_) {}
    } else if (parsed['calibration'] is Map) {
      // Unified backup envelope format (`calibration: {model, labResults}`)
      final calib = Map<String, dynamic>.from(parsed['calibration'] as Map);
      final mStr = calib['model']?.toString();
      if (mStr == 'ou-kalman' || mStr == 'ratio') {
        model = CalibrationModelType.fromId(mStr);
      }
      final rawLabs = calib['labResults'] ?? calib['lab_results'];
      if (rawLabs is List) {
        for (final item in rawLabs) {
          if (item is Map) {
            labs.add(_parseLabEntry(Map<String, dynamic>.from(item)));
          }
        }
      }
    }

    return ValenceUserData(
      weightKg: weightKg,
      physiology: physiology,
      calibrationModel: model,
      labResults: labs,
    );
  }

  static ValenceUserData? tryDecodeJsonString(
    String jsonStr, {
    double fallbackWeightKg = 60.0,
    UserPhysiology? fallbackPhysiology,
    CalibrationModelType fallbackModel = CalibrationModelType.ratio,
  }) {
    final decoded = jsonDecode(jsonStr);
    if (decoded is! Map) return null;
    return ValenceUserData.fromJson(
      Map<String, dynamic>.from(decoded),
      fallbackWeightKg: fallbackWeightKg,
      fallbackPhysiology: fallbackPhysiology,
      fallbackModel: fallbackModel,
    );
  }
}
