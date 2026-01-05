import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Service de nettoyage automatique des données obsolètes
/// Consigne #6: "Suppression des hashs si accident non déclaré dans les 2 heures"
class VideoCleanupService {
  static final VideoCleanupService _instance = VideoCleanupService._internal();
  factory VideoCleanupService() => _instance;
  VideoCleanupService._internal();

  Timer? _cleanupTimer;
  static const Duration ttlDuration = Duration(hours: 2);
  static const Duration cleanupInterval = Duration(minutes: 15);

  /// Démarre le service de nettoyage automatique
  void startAutoCleanup() {
    debugPrint('🧹 VideoCleanupService: Starting auto-cleanup (TTL: 2 hours)');
    
    // Exécuter un nettoyage immédiat
    _performCleanup();
    
    // Planifier des nettoyages périodiques
    _cleanupTimer = Timer.periodic(cleanupInterval, (_) => _performCleanup());
  }

  /// Arrête le service de nettoyage
  void stopAutoCleanup() {
    _cleanupTimer?.cancel();
    _cleanupTimer = null;
    debugPrint('🧹 VideoCleanupService: Auto-cleanup stopped');
  }

  /// Exécute le nettoyage des vidéos obsolètes
  Future<void> _performCleanup() async {
    debugPrint('🧹 Running cleanup check...');
    
    try {
      final cutoffTime = DateTime.now().subtract(ttlDuration);
      int deletedCount = 0;
      
      // 1. Nettoyer les vidéos locales
      final videosDir = await _getVideosDirectory();
      if (videosDir != null && await videosDir.exists()) {
        final files = videosDir.listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.mp4'));
        
        for (final file in files) {
          final modifiedTime = await file.lastModified();
          if (modifiedTime.isBefore(cutoffTime)) {
            await file.delete();
            deletedCount++;
            debugPrint('🗑️ Deleted old video: ${file.path}');
          }
        }
      }
      
      // 2. Nettoyer les métadonnées locales (SharedPreferences)
      await _cleanupMetadata(cutoffTime);
      
      if (deletedCount > 0) {
        debugPrint('🧹 Cleanup complete: $deletedCount files deleted');
      } else {
        debugPrint('✅ No files to cleanup');
      }
    } catch (e) {
      debugPrint('❌ Cleanup error: $e');
    }
  }

  /// Obtient le répertoire des vidéos
  Future<Directory?> _getVideosDirectory() async {
    try {
      if (Platform.isAndroid) {
        return Directory('/storage/emulated/0/Download/Dashcam-Videos');
      } else {
        final appDir = await getApplicationDocumentsDirectory();
        return Directory('${appDir.path}/Dashcam-Videos');
      }
    } catch (e) {
      return null;
    }
  }

  /// Nettoie les métadonnées obsolètes
  Future<void> _cleanupMetadata(DateTime cutoffTime) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys().where((k) => k.startsWith('video_metadata_'));
      
      for (final key in keys) {
        final data = prefs.getString(key);
        if (data != null) {
          // Parser le timestamp de la métadonnée
          // Format: {"sessionId": "...", "timestamp": "2024-01-05T12:00:00Z", ...}
          try {
            final match = RegExp(r'"timestamp"\s*:\s*"([^"]+)"').firstMatch(data);
            if (match != null) {
              final timestamp = DateTime.parse(match.group(1)!);
              if (timestamp.isBefore(cutoffTime)) {
                await prefs.remove(key);
                debugPrint('🗑️ Deleted old metadata: $key');
              }
            }
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('⚠️ Metadata cleanup error: $e');
    }
  }

  /// Force un nettoyage manuel
  Future<int> forceCleanup() async {
    debugPrint('🧹 Forcing cleanup...');
    await _performCleanup();
    return 0;
  }

  /// Libère les ressources
  void dispose() {
    stopAutoCleanup();
  }
}
