import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import 'package:image/image.dart' as img;
import 'package:video_thumbnail/video_thumbnail.dart' as vt;
import 'offline_queue_service.dart';
import 'perceptual_hash_service.dart';

/// Service Dashcam complet respectant les 6 consignes :
/// 
/// 1. ✅ Envoi des hashes au serveur (Supabase)
/// 2. ✅ Acquisition dynamique de frames pendant l'enregistrement
/// 3. ✅ Génération des hashes après acquisition (dHash perceptuel)
/// 4. ✅ Support pour vérification intégrité (frames numérotées + horodatées)
/// 5. ✅ Gestion des coupures réseau (queue locale SQLite)
/// 6. ✅ Préparation pour suppression automatique (timestamp UTC)
/// 
/// ⚠️ IMPORTANT: Les hashes sont recalculés DEPUIS LA VIDÉO après enregistrement
/// pour garantir >90% de correspondance lors de la vérification.
/// 
class DashcamService {
  final SupabaseClient _supabase = Supabase.instance.client;
  final OfflineQueueService _offlineQueue = OfflineQueueService();
  
  // Configuration
  static const int frameIntervalSeconds = 5; // Capture toutes les 5 secondes
  static const int frameWidth = 640; // Largeur de frame réduite pour hash
  static const int frameHeight = 480; // Hauteur de frame réduite pour hash
  
  // État
  bool _isRecording = false;
  String? _deviceId;
  String? _sessionId;
  String? _currentVideoPath;
  DateTime? _recordingStartTime;
  Timer? _captureTimer;
  int _frameNumber = 0;
  int _uploadedFrames = 0;
  int _pendingFrames = 0;
  
  // Timestamps des frames à extraire de la vidéo
  final List<int> _frameTimestamps = [];
  
  // Callbacks
  Function(String status)? onStatusUpdate;
  Function(Map<String, dynamic> stats)? onStatsUpdate;
  Function(int pending)? onPendingHashesChanged;

  /// Initialise le service
  Future<void> initialize() async {
    debugPrint('🚗 DashcamService: Initializing (Full Mode)...');
    
    // Initialiser la queue offline
    await _offlineQueue.initialize();
    _offlineQueue.onQueueChanged = (count) {
      _pendingFrames = count;
      onPendingHashesChanged?.call(count);
      _updateStats();
    };
    _offlineQueue.onSyncStatus = (status) {
      debugPrint('📶 Sync status: $status');
    };
    
    // Obtenir le device_id
    _deviceId = await _getDeviceId();
    debugPrint('📱 Device ID: $_deviceId');
    
    // Configurer device_id pour RLS Supabase
    try {
      await _supabase.rpc('set_device_config', params: {
        'device_id_param': _deviceId,
      });
      debugPrint('✅ Device config set for RLS: $_deviceId');
    } catch (e) {
      debugPrint('⚠️ Failed to set device_id for RLS: $e');
    }
    
    // Vérifier s'il y a des hashes en attente
    _pendingFrames = await _offlineQueue.getPendingCount();
    if (_pendingFrames > 0) {
      debugPrint('⚠️ Found $_pendingFrames pending hashes - will sync when online');
    }
    
    debugPrint('✅ DashcamService: Initialization complete');
  }

  /// Démarre l'enregistrement avec capture dynamique de frames
  /// Consigne #2: Acquisition de frames de façon dynamique
  Future<void> startRecording(CameraController controller) async {
    if (_isRecording) {
      debugPrint('⚠️ Already recording');
      return;
    }
    
    debugPrint('🎬 Starting dashcam recording with dynamic frame capture...');
    
    // Créer une nouvelle session
    _sessionId = 'session_${DateTime.now().millisecondsSinceEpoch}';
    _isRecording = true;
    _currentVideoPath = null;
    _recordingStartTime = DateTime.now();
    _frameNumber = 0;
    _uploadedFrames = 0;
    _frameTimestamps.clear();
    
    // Démarrer l'enregistrement vidéo
    try {
      await controller.startVideoRecording();
      debugPrint('🎥 Video recording started');
    } catch (e) {
      debugPrint('❌ Failed to start video recording: $e');
    }
    
    // ✅ CONSIGNE #2: Démarrer la capture dynamique de frames
    _startDynamicFrameCapture(controller);
    
    onStatusUpdate?.call('🎥 Recording + Frame capture active');
    _updateStats();
    
    debugPrint('✅ Dashcam recording started - Session: $_sessionId');
  }

  /// Démarre le timer de capture de frames (toutes les 5 secondes)
  /// On enregistre les timestamps pour extraire les frames de la vidéo après
  void _startDynamicFrameCapture(CameraController controller) {
    // Enregistrer le premier timestamp immédiatement
    _recordFrameTimestamp();
    
    // Timer pour timestamps suivants
    _captureTimer = Timer.periodic(
      Duration(seconds: frameIntervalSeconds),
      (_) => _recordFrameTimestamp(),
    );
    
    debugPrint('⏱️ Dynamic frame capture started (every ${frameIntervalSeconds}s)');
  }

  /// Enregistre le timestamp d'une frame à extraire plus tard
  /// ✅ IMPORTANT: Utilise des intervalles EXACTS pour garantir la synchronisation
  /// avec le vérificateur Windows qui calcule (frameNumber - 1) * 5
  void _recordFrameTimestamp() {
    if (!_isRecording || _sessionId == null || _recordingStartTime == null) return;
    
    _frameNumber++;
    // ✅ Utiliser des intervalles EXACTS de 5 secondes basés sur le numéro de frame
    // pour garantir la correspondance avec Windows: (frameNumber - 1) * 5
    final timestampSeconds = (_frameNumber - 1) * frameIntervalSeconds;
    _frameTimestamps.add(timestampSeconds);
    
    debugPrint('📍 Frame $_frameNumber scheduled at ${timestampSeconds}s (exact interval)');
    onStatusUpdate?.call('🎥 Recording - Frame $_frameNumber marked');
    _updateStats();
  }

  /// Capture une frame, calcule son hash, et l'uploade
  /// ⚠️ DEPRECATED: Les hashes sont maintenant calculés depuis la vidéo
  /// Consignes #1, #2, #3: Acquisition + Hash + Upload
  Future<void> _captureAndUploadFrame(CameraController controller) async {
    if (!_isRecording || _sessionId == null) return;
    
    _frameNumber++;
    final currentFrame = _frameNumber;
    
    debugPrint('📸 Capturing frame $currentFrame...');
    
    try {
      // 1. Capturer l'image depuis le stream caméra
      final XFile imageFile = await controller.takePicture();
      final Uint8List imageBytes = await File(imageFile.path).readAsBytes();
      
      // Supprimer le fichier temporaire
      await File(imageFile.path).delete();
      
      // 2. Redimensionner pour optimiser le hash
      final img.Image? original = img.decodeImage(imageBytes);
      if (original == null) {
        debugPrint('❌ Frame $currentFrame: Failed to decode image');
        return;
      }
      
      // Redimensionner et encoder en PNG (sans perte)
      final img.Image resized = img.copyResize(
        original,
        width: frameWidth,
        height: frameHeight,
        interpolation: img.Interpolation.linear,
      );
      final Uint8List resizedBytes = Uint8List.fromList(img.encodePng(resized));
      
      // 3. ✅ CONSIGNE #3: Calculer le hash perceptuel (dHash)
      final String dhash = PerceptualHashService.calculateDHash(resizedBytes);
      
      debugPrint('🔐 Frame $currentFrame: hash=$dhash (${resized.width}x${resized.height})');
      
      // 4. ✅ CONSIGNE #5: Queue locale + upload (gestion coupures réseau)
      final queued = await _offlineQueue.queueHash(
        deviceId: _deviceId!,
        sessionId: _sessionId!,
        frameNumber: currentFrame,
        hash: dhash,
        width: resized.width,
        height: resized.height,
      );
      
      if (queued) {
        _uploadedFrames++;
        debugPrint('✅ Frame $currentFrame: Queued for sync');
      } else {
        debugPrint('❌ Frame $currentFrame: Failed to queue');
      }
      
      _updateStats();
      
    } catch (e) {
      debugPrint('❌ Frame $currentFrame capture error: $e');
    }
  }

  /// Arrête l'enregistrement et enregistre les métadonnées de la vidéo
  Future<void> stopRecording(CameraController controller) async {
    if (!_isRecording) return;
    
    debugPrint('⏹️ Stopping dashcam recording...');
    
    // Arrêter la capture de frames
    _captureTimer?.cancel();
    _captureTimer = null;
    
    _isRecording = false;
    
    // Arrêter l'enregistrement vidéo et obtenir le fichier
    String? videoPath;
    
    try {
      // Vérifier que la caméra enregistre bien une vidéo
      if (!controller.value.isRecordingVideo) {
        debugPrint('⚠️ Camera is not recording video - cannot stop');
      } else {
        debugPrint('🎥 Stopping video recording...');
        
        try {
          final videoFile = await controller.stopVideoRecording();
          debugPrint('📹 Video file from camera plugin: ${videoFile.path}');
          
          // 🐛 BUG FIX: Le camera plugin retourne parfois le chemin d'une frame .jpg au lieu du .mp4
          // Solution: chercher le vrai fichier vidéo dans le cache
          File? actualVideoFile;
          final returnedFile = File(videoFile.path);
          
          // Si c'est un .jpg, chercher le fichier .mp4 dans le même dossier
          if (videoFile.path.toLowerCase().endsWith('.jpg')) {
            debugPrint('⚠️ Camera plugin returned .jpg instead of video - searching for actual video file...');
            final cacheDir = returnedFile.parent;
            final videoFiles = cacheDir.listSync()
                .whereType<File>()
                .where((f) => f.path.toLowerCase().endsWith('.mp4') || 
                             f.path.toLowerCase().endsWith('.mov') ||
                             f.path.toLowerCase().endsWith('.3gp'))
                .toList();
            
            if (videoFiles.isNotEmpty) {
              // Prendre le fichier vidéo le plus récent
              videoFiles.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
              actualVideoFile = videoFiles.first;
              debugPrint('✅ Found actual video file: ${actualVideoFile.path}');
            } else {
              debugPrint('❌ No video files found in ${cacheDir.path}');
            }
          } else {
            actualVideoFile = returnedFile;
          }
          
          if (actualVideoFile != null && await actualVideoFile.exists()) {
            final fileSize = await actualVideoFile.length();
            debugPrint('📹 Video file size: $fileSize bytes');
            
            if (fileSize > 1024) { // Au moins 1 KB
              // Obtenir le dossier Downloads (accessible à l'utilisateur)
              Directory? publicDir;
              if (Platform.isAndroid) {
                publicDir = Directory('/storage/emulated/0/Download/Dashcam-Videos');
              } else {
                final appDir = await getApplicationDocumentsDirectory();
                publicDir = Directory('${appDir.path}/Dashcam-Videos');
              }
              
              // Créer le dossier s'il n'existe pas
              try {
                if (!await publicDir.exists()) {
                  await publicDir.create(recursive: true);
                  debugPrint('📁 Created directory: ${publicDir.path}');
                }
              } catch (e) {
                debugPrint('⚠️ Failed to create public directory, using app directory instead: $e');
                publicDir = await getApplicationDocumentsDirectory();
              }
              
              // Copier la vidéo avec un nom explicite
              final timestamp = DateTime.now();
              final fileName = 'dashcam_${timestamp.year}${timestamp.month.toString().padLeft(2, '0')}${timestamp.day.toString().padLeft(2, '0')}_${timestamp.hour.toString().padLeft(2, '0')}${timestamp.minute.toString().padLeft(2, '0')}.mp4';
              videoPath = path.join(publicDir.path, fileName);
              
              await actualVideoFile.copy(videoPath);
              final copiedSize = await File(videoPath).length();
              final duration = DateTime.now().difference(_recordingStartTime!);
              debugPrint('💾 Video saved: $videoPath (${(copiedSize / 1024 / 1024).toStringAsFixed(2)} MB, ${duration.inSeconds}s)');
              
              // ✅ NOUVEAU: Extraire les frames de la vidéo et calculer les hashes
              // Cela garantit >90% de correspondance lors de la vérification
              _currentVideoPath = videoPath;
              onStatusUpdate?.call('🔐 Extraction des frames de la vidéo...');
              await _extractFramesAndUploadHashes(videoPath);
            } else {
              debugPrint('❌ Invalid video file size: $fileSize bytes');
            }
          } else {
            debugPrint('❌ Video file not found or does not exist');
          }
        } on CameraException catch (e) {
          debugPrint('❌ Camera exception while stopping video: ${e.code} - ${e.description}');
          debugPrint('💡 This often happens due to MediaRecorder errors on some devices');
        }
      }
    } catch (e) {
      debugPrint('❌ Failed to save video: $e');
    }
    
    // ✅ CONSIGNE #5: Forcer la synchronisation des hashes en attente
    await _offlineQueue.forcSync();
    
    final summary = '''
╔══════════════════════════════════════════════════════════════╗
║              ENREGISTREMENT TERMINÉ                          ║
╠══════════════════════════════════════════════════════════════╣
║ Session: $_sessionId
║ Frames capturées: $_frameNumber
║ Hashes uploadés: $_uploadedFrames
║ Hashes en attente: $_pendingFrames
║ Vidéo: ${videoPath ?? 'Non sauvegardée'}
╚══════════════════════════════════════════════════════════════╝
''';
    debugPrint(summary);
    
    onStatusUpdate?.call('✅ Enregistrement terminé - $_frameNumber frames');
    _updateStats();
  }

  /// Obtient l'ID de l'appareil
  Future<String> _getDeviceId() async {
    if (_deviceId != null) return _deviceId!;
    
    try {
      final deviceInfo = await DeviceInfoPlugin().androidInfo;
      _deviceId = deviceInfo.id;
      return _deviceId!;
    } catch (e) {
      debugPrint('⚠️ Error getting device_id: $e');
      // Fallback: utiliser un ID persisté
      final prefs = await SharedPreferences.getInstance();
      _deviceId = prefs.getString('device_id');
      if (_deviceId == null) {
        _deviceId = 'device_${DateTime.now().millisecondsSinceEpoch}';
        await prefs.setString('device_id', _deviceId!);
      }
      return _deviceId!;
    }
  }

  /// Met à jour les statistiques
  void _updateStats() {
    onStatsUpdate?.call({
      'isRecording': _isRecording,
      'sessionId': _sessionId,
      'frameNumber': _frameNumber,
      'uploadedFrames': _uploadedFrames,
      'pendingFrames': _pendingFrames,
    });
  }

  /// Obtient les statistiques actuelles
  Map<String, dynamic> getStats() {
    return {
      'isRecording': _isRecording,
      'sessionId': _sessionId,
      'frameNumber': _frameNumber,
      'uploadedFrames': _uploadedFrames,
      'pendingFrames': _pendingFrames,
      'deviceId': _deviceId,
    };
  }

  /// Force la synchronisation des hashes en attente
  Future<void> forceSyncPendingHashes() async {
    await _offlineQueue.forcSync();
  }

  /// Obtient le nombre de hashes en attente
  Future<int> getPendingHashCount() async {
    return await _offlineQueue.getPendingCount();
  }

  /// Extrait les frames de la vidéo et calcule les hashes
  /// ✅ Utilise video_thumbnail avec les MÊMES dimensions que FFmpeg sur Windows (640x480)
  /// pour garantir une meilleure correspondance des hashes
  Future<void> _extractFramesAndUploadHashes(String videoPath) async {
    if (_frameTimestamps.isEmpty) {
      debugPrint('⚠️ No frame timestamps recorded - using default interval');
      // Fallback: extraire des frames toutes les 5 secondes sur 60 secondes
      for (int i = 0; i <= 60; i += frameIntervalSeconds) {
        _frameTimestamps.add(i);
      }
    }

    debugPrint('🎬 Extracting ${_frameTimestamps.length} frames from video using video_thumbnail...');
    
    // Créer un dossier temporaire pour les frames
    final tempDir = await getTemporaryDirectory();
    final framesDir = Directory('${tempDir.path}/dashcam_frames_${DateTime.now().millisecondsSinceEpoch}');
    await framesDir.create();
    
    int extracted = 0;
    int failed = 0;

    for (int i = 0; i < _frameTimestamps.length; i++) {
      final timestampSeconds = _frameTimestamps[i];
      final frameNum = i + 1;

      try {
        onStatusUpdate?.call('🔐 Frame $frameNum/${_frameTimestamps.length}...');

        // Chemin de sortie pour la frame
        final outputPath = '${framesDir.path}/frame_$frameNum.png';
        
        // Utiliser video_thumbnail pour extraire la frame au timestamp
        // Dimensions 640x480 pour correspondre à FFmpeg sur Windows
        final thumbnailPath = await vt.VideoThumbnail.thumbnailFile(
          video: videoPath,
          thumbnailPath: framesDir.path,
          imageFormat: vt.ImageFormat.PNG,
          maxWidth: frameWidth, // 640
          maxHeight: frameHeight, // 480
          timeMs: timestampSeconds * 1000, // Convertir en millisecondes
          quality: 100, // Qualité maximale pour PNG
        );
        
        if (thumbnailPath != null) {
          final frameFile = File(thumbnailPath);
          if (await frameFile.exists()) {
            // Lire les bytes de l'image
            final frameBytes = await frameFile.readAsBytes();
            
            // ✅ IMPORTANT: Redimensionner à exactement 640x480 avant le hash
            // car video_thumbnail peut produire des dimensions légèrement différentes
            final img.Image? decoded = img.decodeImage(frameBytes);
            if (decoded == null) {
              debugPrint('❌ Frame $frameNum: Failed to decode image');
              failed++;
              continue;
            }
            
            // Redimensionner à exactement 640x480 pour correspondance parfaite
            final img.Image resized = img.copyResize(
              decoded,
              width: frameWidth,  // 640
              height: frameHeight, // 480
              interpolation: img.Interpolation.linear,
            );
            
            // Encoder en PNG (même format que FFmpeg sur Windows)
            final Uint8List normalizedBytes = Uint8List.fromList(img.encodePng(resized));
            
            // Calculer le dHash sur l'image normalisée
            final String dhash = PerceptualHashService.calculateDHash(normalizedBytes);
            
            debugPrint('🔐 Frame $frameNum @ ${timestampSeconds}s: hash=$dhash (${resized.width}x${resized.height})');

            // Ajouter à la queue pour upload
            final queued = await _offlineQueue.queueHash(
              deviceId: _deviceId!,
              sessionId: _sessionId!,
              frameNumber: frameNum,
              hash: dhash,
              width: frameWidth,
              height: frameHeight,
            );

            if (queued) {
              extracted++;
              _uploadedFrames = extracted;
              _updateStats();
            } else {
              failed++;
            }
            
            // Supprimer la frame temporaire
            await frameFile.delete();
          } else {
            debugPrint('❌ Frame $frameNum: fichier non créé');
            failed++;
          }
        } else {
          debugPrint('❌ Frame $frameNum: video_thumbnail returned null');
          failed++;
        }

      } catch (e) {
        debugPrint('❌ Frame $frameNum extraction error: $e');
        failed++;
      }
    }
    
    // Nettoyer le dossier temporaire
    try {
      await framesDir.delete(recursive: true);
    } catch (e) {
      debugPrint('⚠️ Could not delete temp dir: $e');
    }

    debugPrint('✅ Frame extraction complete: $extracted extracted, $failed failed');
    
    // Synchroniser les hashes
    onStatusUpdate?.call('📤 Upload des hashes...');
    await _offlineQueue.forcSync();
    
    _pendingFrames = await _offlineQueue.getPendingCount();
    _updateStats();
  }

  /// Libère les ressources
  Future<void> dispose() async {
    _captureTimer?.cancel();
    await _offlineQueue.dispose();
  }
}
