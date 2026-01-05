import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as path;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Service de queue locale pour gérer les coupures réseau
/// Consigne #5: "En cas de panne réseau, stocker les hashs côté client"
class OfflineQueueService {
  static final OfflineQueueService _instance = OfflineQueueService._internal();
  factory OfflineQueueService() => _instance;
  OfflineQueueService._internal();

  Database? _database;
  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  bool _isSyncing = false;
  
  // Callbacks
  Function(int pendingCount)? onQueueChanged;
  Function(String message)? onSyncStatus;

  /// Initialise le service et la base de données
  Future<void> initialize() async {
    debugPrint('📦 OfflineQueueService: Initializing...');
    
    // Ouvrir la base de données SQLite
    final dbPath = await getDatabasesPath();
    final dbFile = path.join(dbPath, 'dashcam_queue.db');
    
    _database = await openDatabase(
      dbFile,
      version: 1,
      onCreate: (db, version) async {
        // Table pour stocker les hashes en attente
        await db.execute('''
          CREATE TABLE pending_hashes (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            device_id TEXT NOT NULL,
            session_id TEXT NOT NULL,
            frame_number INTEGER NOT NULL,
            hash TEXT NOT NULL,
            width INTEGER,
            height INTEGER,
            timestamp TEXT NOT NULL,
            created_at TEXT NOT NULL,
            retry_count INTEGER DEFAULT 0,
            UNIQUE(session_id, frame_number)
          )
        ''');
        debugPrint('✅ Queue database created');
      },
    );
    
    // Écouter les changements de connectivité
    _connectivitySubscription = _connectivity.onConnectivityChanged.listen(
      _onConnectivityChanged,
    );
    
    // Synchroniser les données en attente au démarrage
    await _syncPendingHashes();
    
    debugPrint('✅ OfflineQueueService: Initialized');
  }

  /// Ajoute un hash à la queue (local d'abord)
  Future<bool> queueHash({
    required String deviceId,
    required String sessionId,
    required int frameNumber,
    required String hash,
    int? width,
    int? height,
  }) async {
    if (_database == null) {
      debugPrint('❌ Queue not initialized');
      return false;
    }
    
    final timestamp = DateTime.now().toUtc().toIso8601String();
    
    try {
      // Sauvegarder localement d'abord
      await _database!.insert(
        'pending_hashes',
        {
          'device_id': deviceId,
          'session_id': sessionId,
          'frame_number': frameNumber,
          'hash': hash,
          'width': width ?? 0,
          'height': height ?? 0,
          'timestamp': timestamp,
          'created_at': timestamp,
          'retry_count': 0,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      
      debugPrint('💾 Hash queued locally: session=$sessionId, frame=$frameNumber');
      
      // Notifier du changement
      final pendingCount = await getPendingCount();
      onQueueChanged?.call(pendingCount);
      
      // Tenter d'uploader immédiatement si connexion disponible
      _syncPendingHashes();
      
      return true;
    } catch (e) {
      debugPrint('❌ Failed to queue hash: $e');
      return false;
    }
  }

  /// Synchronise les hashes en attente avec le serveur
  Future<void> _syncPendingHashes() async {
    if (_isSyncing || _database == null) return;
    
    // Vérifier la connectivité
    final connectivityResult = await _connectivity.checkConnectivity();
    if (connectivityResult.contains(ConnectivityResult.none)) {
      debugPrint('📵 No network - sync skipped');
      onSyncStatus?.call('Hors ligne - ${await getPendingCount()} hash(s) en attente');
      return;
    }
    
    _isSyncing = true;
    onSyncStatus?.call('Synchronisation en cours...');
    
    try {
      final supabase = Supabase.instance.client;
      
      // Récupérer les hashes en attente
      final pending = await _database!.query(
        'pending_hashes',
        orderBy: 'created_at ASC',
        limit: 50, // Par batch de 50
      );
      
      if (pending.isEmpty) {
        debugPrint('✅ No pending hashes to sync');
        onSyncStatus?.call('Synchronisé');
        return;
      }
      
      debugPrint('📤 Syncing ${pending.length} pending hashes...');
      int synced = 0;
      int failed = 0;
      
      for (final row in pending) {
        try {
          debugPrint('📤 Uploading frame ${row['frame_number']} to Supabase...');
          
          // Upload vers Supabase
          final response = await supabase.from('frames').insert({
            'device_id': row['device_id'],
            'session_id': row['session_id'],
            'frame_number': row['frame_number'],
            'hash': row['hash'],
            'width': row['width'],
            'height': row['height'],
            'timestamp': row['timestamp'],
          }).select();
          
          debugPrint('📥 Supabase response: $response');
          
          // Supprimer de la queue locale après succès
          await _database!.delete(
            'pending_hashes',
            where: 'id = ?',
            whereArgs: [row['id']],
          );
          
          synced++;
          debugPrint('✅ Synced: session=${row['session_id']}, frame=${row['frame_number']}');
        } on PostgrestException catch (e) {
          // Erreur Supabase spécifique
          debugPrint('❌ Supabase error for frame ${row['frame_number']}: ${e.code} - ${e.message}');
          debugPrint('   Details: ${e.details}');
          debugPrint('   Hint: ${e.hint}');
          
          await _database!.update(
            'pending_hashes',
            {'retry_count': (row['retry_count'] as int) + 1},
            where: 'id = ?',
            whereArgs: [row['id']],
          );
          failed++;
        } catch (e) {
          // Autre erreur
          debugPrint('❌ Sync failed for frame ${row['frame_number']}: $e');
          
          await _database!.update(
            'pending_hashes',
            {'retry_count': (row['retry_count'] as int) + 1},
            where: 'id = ?',
            whereArgs: [row['id']],
          );
          failed++;
        }
      }
      
      final remaining = await getPendingCount();
      onSyncStatus?.call('Synced: $synced, Failed: $failed, Remaining: $remaining');
      onQueueChanged?.call(remaining);
      
      debugPrint('📊 Sync complete: $synced synced, $failed failed, $remaining remaining');
      
    } catch (e) {
      debugPrint('❌ Sync error: $e');
      onSyncStatus?.call('Erreur de synchronisation');
    } finally {
      _isSyncing = false;
    }
  }

  /// Appelé quand la connectivité change
  void _onConnectivityChanged(List<ConnectivityResult> results) {
    debugPrint('📶 Connectivity changed: $results');
    
    if (!results.contains(ConnectivityResult.none)) {
      // Connexion rétablie - synchroniser
      debugPrint('🌐 Network available - triggering sync');
      _syncPendingHashes();
    } else {
      onSyncStatus?.call('Hors ligne');
    }
  }

  /// Obtient le nombre de hashes en attente
  Future<int> getPendingCount() async {
    if (_database == null) return 0;
    
    final result = await _database!.rawQuery(
      'SELECT COUNT(*) as count FROM pending_hashes',
    );
    return result.first['count'] as int? ?? 0;
  }

  /// Obtient tous les hashes en attente
  Future<List<Map<String, dynamic>>> getPendingHashes() async {
    if (_database == null) return [];
    
    return await _database!.query(
      'pending_hashes',
      orderBy: 'created_at ASC',
    );
  }

  /// Supprime les hashes d'une session spécifique
  Future<int> clearSession(String sessionId) async {
    if (_database == null) return 0;
    
    return await _database!.delete(
      'pending_hashes',
      where: 'session_id = ?',
      whereArgs: [sessionId],
    );
  }

  /// Supprime tous les hashes en attente
  Future<int> clearAll() async {
    if (_database == null) return 0;
    
    return await _database!.delete('pending_hashes');
  }

  /// Force la synchronisation
  Future<void> forcSync() async {
    await _syncPendingHashes();
  }

  /// Vérifie si une connexion réseau est disponible
  Future<bool> hasNetworkConnection() async {
    final result = await _connectivity.checkConnectivity();
    return !result.contains(ConnectivityResult.none);
  }

  /// Libère les ressources
  Future<void> dispose() async {
    await _connectivitySubscription?.cancel();
    await _database?.close();
    _database = null;
  }
}
