import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../config/app_config.dart';
import 'api_service.dart';
import 'local_db_service.dart';

class SyncService {
  static final SyncService _instance = SyncService._internal();
  factory SyncService() => _instance;
  SyncService._internal();

  final _api   = ApiService();
  final _local = LocalDbService();

  // -------------------------------------------------------
  // CONNECTIVITY
  // -------------------------------------------------------

  Future<bool> isOnline() async {
    final result = await Connectivity().checkConnectivity();
    return !result.contains(ConnectivityResult.none);
  }

  // -------------------------------------------------------
  // FULL SYNC
  // -------------------------------------------------------

  /// Full sync: push offline records, then pull from server.
  Future<SyncResult> sync({String? barangay}) async {
    if (!await isOnline()) {
      return const SyncResult(success: false, message: 'No internet connection');
    }

    try {
      final prefs    = await SharedPreferences.getInstance();
      final lastSync = prefs.getString(AppConfig.lastSyncKey);

      // 1. Push offline records (native only)
      int offlinePushed = 0;
      int offlineConflicts = 0;
      if (!kIsWeb) {
        (offlinePushed, offlineConflicts) = await _pushOffline();
      }

      // 2. Pull from server
      final pullResult = await _api.syncPull(since: lastSync, barangay: barangay);

      if (pullResult['success'] == true) {
        final data = pullResult['data'] as Map<String, dynamic>;

        final beneficiaries = _toMapList(data['beneficiaries']);
        final assessments   = _toMapList(data['assessments']);
        final barangays     = List<String>.from(data['barangays'] ?? []);

        if (!kIsWeb) {
          await _local.upsertBeneficiaries(beneficiaries);
          await _local.upsertAssessments(assessments);
          await _local.upsertBarangays(barangays);
        }

        // 3. Save sync timestamp
        final syncedAt = data['synced_at'] as String? ?? DateTime.now().toIso8601String();
        await prefs.setString(AppConfig.lastSyncKey, syncedAt);

        String syncMsg;
        if (offlinePushed > 0 && beneficiaries.isEmpty && assessments.isEmpty) {
          syncMsg = '$offlinePushed offline record${offlinePushed > 1 ? 's' : ''} uploaded successfully';
        } else if (offlinePushed > 0) {
          syncMsg = '$offlinePushed uploaded, ${beneficiaries.length} beneficiar${beneficiaries.length == 1 ? 'y' : 'ies'} & ${assessments.length} assessment${assessments.length == 1 ? '' : 's'} downloaded';
        } else {
          syncMsg = 'Synced ${beneficiaries.length} beneficiar${beneficiaries.length == 1 ? 'y' : 'ies'}, ${assessments.length} assessment${assessments.length == 1 ? '' : 's'}';
        }
        if (offlineConflicts > 0) {
          syncMsg += ' • $offlineConflicts duplicate assessment${offlineConflicts > 1 ? 's' : ''} already on server — please verify with supervisor';
        }
        return SyncResult(
          success:              true,
          message:              syncMsg,
          beneficiariesSynced:  beneficiaries.length,
          assessmentsSynced:    assessments.length,
          offlinePushed:        offlinePushed,
          conflictsCount:       offlineConflicts,
          syncedAt:             syncedAt,
        );
      } else {
        return SyncResult(
          success: false,
          message: pullResult['message'] as String? ?? 'Sync failed',
        );
      }
    } catch (e) {
      return SyncResult(success: false, message: 'Sync error: $e');
    }
  }

  // -------------------------------------------------------
  // FULL SYNC (no since — forces pull of all records)
  // -------------------------------------------------------

  /// Same as [sync] but ignores the last-sync timestamp so all records
  /// are re-pulled from the server. Useful to pick up validation status
  /// changes that incremental sync might have missed.
  Future<SyncResult> syncFull({String? barangay}) async {
    if (!await isOnline()) {
      return const SyncResult(success: false, message: 'No internet connection');
    }

    try {
      int offlinePushed = 0;
      int offlineConflicts = 0;
      if (!kIsWeb) {
        (offlinePushed, offlineConflicts) = await _pushOffline();
      }

      final pullResult = await _api.syncPull(since: null, barangay: barangay);

      if (pullResult['success'] == true) {
        final data = pullResult['data'] as Map<String, dynamic>;

        final beneficiaries = _toMapList(data['beneficiaries']);
        final assessments   = _toMapList(data['assessments']);
        final barangays     = List<String>.from(data['barangays'] ?? []);

        if (!kIsWeb) {
          await _local.upsertBeneficiaries(beneficiaries);
          await _local.upsertAssessments(assessments);
          await _local.upsertBarangays(barangays);
        }

        final prefs    = await SharedPreferences.getInstance();
        final syncedAt = data['synced_at'] as String? ?? DateTime.now().toIso8601String();
        await prefs.setString(AppConfig.lastSyncKey, syncedAt);

        String syncMsgFull;
        if (offlinePushed > 0 && beneficiaries.isEmpty && assessments.isEmpty) {
          syncMsgFull = '$offlinePushed offline record${offlinePushed > 1 ? 's' : ''} uploaded successfully';
        } else if (offlinePushed > 0) {
          syncMsgFull = '$offlinePushed uploaded, ${beneficiaries.length} beneficiar${beneficiaries.length == 1 ? 'y' : 'ies'} & ${assessments.length} assessment${assessments.length == 1 ? '' : 's'} downloaded';
        } else {
          syncMsgFull = 'Synced ${beneficiaries.length} beneficiar${beneficiaries.length == 1 ? 'y' : 'ies'}, ${assessments.length} assessment${assessments.length == 1 ? '' : 's'}';
        }
        if (offlineConflicts > 0) {
          syncMsgFull += ' • $offlineConflicts duplicate assessment${offlineConflicts > 1 ? 's' : ''} already on server — please verify with supervisor';
        }
        return SyncResult(
          success:             true,
          message:             syncMsgFull,
          beneficiariesSynced: beneficiaries.length,
          assessmentsSynced:   assessments.length,
          offlinePushed:       offlinePushed,
          conflictsCount:      offlineConflicts,
          syncedAt:            syncedAt,
        );
      } else {
        return SyncResult(
          success: false,
          message: pullResult['message'] as String? ?? 'Sync failed',
        );
      }
    } catch (e) {
      return SyncResult(success: false, message: 'Sync error: $e');
    }
  }

  // -------------------------------------------------------
  // PUSH OFFLINE RECORDS
  // -------------------------------------------------------

  /// Returns (pushed, conflicts) — pushed = records synced, conflicts = duplicates found on server.
  Future<(int, int)> _pushOffline() async {
    final unsyncedBenes       = await _local.getUnsyncedBeneficiaries();
    final unsyncedAssessments = await _local.getUnsyncedAssessments();

    if (unsyncedBenes.isEmpty && unsyncedAssessments.isEmpty) return (0, 0);

    final result = await _api.syncPush(
      beneficiaries: unsyncedBenes,
      assessments:   unsyncedAssessments,
    );

    if (result['success'] == true) {
      final data     = result['data'] as Map<String, dynamic>;
      final rawIdMap = data['id_map'];
      final idMap    = (rawIdMap is Map)
          ? Map<String, dynamic>.from(rawIdMap)
          : <String, dynamic>{};

      for (final entry in idMap.entries) {
        await _local.markBeneficiarySynced(entry.key, entry.value as int);
      }

      final created = List<Map<String, dynamic>>.from(
        data['results']?['created'] ?? [],
      );
      for (final item in created) {
        if (item['type'] == 'assessment' && item['local_id'] != null) {
          await _local.markAssessmentSynced(
            item['local_id'] as String,
            item['server_id'] as int,
          );
        }
        if (item['type'] == 'beneficiary' && item['local_id'] != null
            && !idMap.containsKey(item['local_id'])) {
          // Beneficiary was in created but not in idMap — mark it synced too.
          await _local.markBeneficiarySynced(
            item['local_id'] as String,
            item['server_id'] as int,
          );
        }
      }

      final conflicts = (data['results']?['conflicts'] as List?)?.length ?? 0;

      // created contains all pushed records (benes + assessments).
      // idMap is a subset for beneficiary ID mapping — don't add both.
      return (created.length, conflicts);
    }
    return (0, 0);
  }

  // -------------------------------------------------------
  // HELPERS
  // -------------------------------------------------------

  List<Map<String, dynamic>> _toMapList(dynamic raw) {
    if (raw == null) return [];
    return (raw as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<String?> getLastSyncTime() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(AppConfig.lastSyncKey);
  }

  Future<int> getUnsyncedCount() async {
    if (kIsWeb) return 0;
    return _local.getUnsyncedCount();
  }
}

// -------------------------------------------------------
// RESULT MODEL
// -------------------------------------------------------

class SyncResult {
  final bool   success;
  final String message;
  final int    beneficiariesSynced;
  final int    assessmentsSynced;
  final int    offlinePushed;
  final int    conflictsCount;
  final String? syncedAt;

  const SyncResult({
    required this.success,
    required this.message,
    this.beneficiariesSynced = 0,
    this.assessmentsSynced   = 0,
    this.offlinePushed       = 0,
    this.conflictsCount      = 0,
    this.syncedAt,
  });
}
