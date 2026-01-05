import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:image/image.dart' as img;
import 'perceptual_hash_service.dart';

/// Service de vérification d'authenticité vidéo pour l'assureur
/// Compare les hash extraits d'une vidéo avec ceux enregistrés sur le serveur
/// 
/// IMPORTANT: Les hashes sont capturés pendant l'enregistrement (JPEG)
/// et comparés avec des frames extraites de la vidéo (H.264).
/// En raison de la compression vidéo, le seuil de similarité est adaptatif:
/// - Mode STRICT (100%): Hashes générés depuis la même vidéo
/// - Mode CAPTURE (45-55%): Hashes capturés pendant l'enregistrement
class VideoVerificationService {
  final SupabaseClient _supabase = Supabase.instance.client;
  
  /// Seuil de similarité pour les hashes capturés pendant l'enregistrement
  /// En raison de la différence JPEG vs H.264, la similarité attendue est ~45-55%
  static const double captureModeSimilarityThreshold = 0.40;
  
  /// Seuil de similarité pour les hashes générés depuis la vidéo (mode strict)
  static const double strictModeSimilarityThreshold = 0.90;

  /// Vérifie l'authenticité complète d'une vidéo
  /// [useCaptureMode]: true si les hashes ont été capturés pendant l'enregistrement
  Future<VideoVerificationResult> verifyVideo({
    required String videoPath,
    required String sessionId,
    bool useCaptureMode = true, // Par défaut: mode capture (JPEG pendant enregistrement)
  }) async {
    debugPrint('🔍 === VÉRIFICATION VIDÉO DÉMARRÉE ===');
    debugPrint('📹 Fichier vidéo: $videoPath');
    debugPrint('📋 Mode: ${useCaptureMode ? "CAPTURE (seuil 40%)" : "STRICT (seuil 90%)"}');
    
    // 🔧 Normaliser le session_id (ajouter "session_" si absent)
    final normalizedSessionId = sessionId.startsWith('session_') 
        ? sessionId 
        : 'session_$sessionId';
    
    debugPrint('🆔 Session ID (entrée): $sessionId');
    debugPrint('🆔 Session ID (normalisé): $normalizedSessionId');

    final result = VideoVerificationResult();
    result.verificationMode = useCaptureMode ? 'CAPTURE' : 'STRICT';

    try {
      // 1. Récupérer tous les hash de la session depuis le serveur
      debugPrint('📡 Récupération des hash depuis le serveur...');
      final serverHashes = await _getSessionHashes(normalizedSessionId);
      debugPrint('📊 ${serverHashes.length} frames enregistrées sur le serveur');

      if (serverHashes.isEmpty) {
        result.isAuthentic = false;
        result.errorMessage = 'Aucune frame trouvée pour cette session';
        result.verdict = 'FRAUDE: Session inexistante ou vide';
        return result;
      }

      // 2. Extraire les frames de la vidéo fournie
      debugPrint('🎬 Extraction des frames de la vidéo...');
      final extractedFrames = await _extractFramesFromVideo(videoPath, serverHashes);
      debugPrint('📊 ${extractedFrames.length} frames extraites de la vidéo');

      if (extractedFrames.isEmpty) {
        result.isAuthentic = false;
        result.errorMessage = 'Échec de l\'extraction des frames vidéo';
        result.verdict = 'ERREUR: Impossible d\'extraire les frames';
        return result;
      }

      // 3. Comparer les hash avec le seuil approprié
      debugPrint('🔍 Comparaison des hash...');
      final threshold = useCaptureMode 
          ? captureModeSimilarityThreshold 
          : strictModeSimilarityThreshold;
      return await _compareHashes(serverHashes, extractedFrames, threshold);

    } catch (e) {
      result.isAuthentic = false;
      result.errorMessage = 'Erreur lors de la vérification: $e';
      result.verdict = 'ERREUR: ${e.toString()}';
      debugPrint('❌ Erreur vérification: $e');
      return result;
    }
  }

  /// Récupère les hash d'une session depuis le serveur
  Future<List<FrameHashRecord>> _getSessionHashes(String sessionId) async {
    try {
      final response = await _supabase
          .from('frames')
          .select('frame_number, hash, timestamp, width, height')
          .eq('session_id', sessionId)
          .order('frame_number');

      // Filtrer les hash valides (dHash = 16 caractères hex)
      return (response as List)
          .map((item) => FrameHashRecord.fromJson(item))
          .where((frame) {
            // Accepter seulement les dHash (16 caractères)
            if (frame.hash.length == 16) {
              return true;
            } else {
              debugPrint('⚠️ Frame ${frame.frameNumber}: hash invalide (${frame.hash.length} caractères, attendu 16)');
              // Afficher seulement les premiers caractères disponibles
              final preview = frame.hash.length > 16 ? frame.hash.substring(0, 16) : frame.hash;
              debugPrint('   Hash: $preview...');
              return false;
            }
          })
          .toList();
    } catch (e) {
      debugPrint('❌ Erreur récupération hash: $e');
      return [];
    }
  }

  /// Extrait les frames d'une vidéo aux timestamps spécifiques (toutes les 5 secondes)
  Future<List<ExtractedFrame>> _extractFramesFromVideo(
    String videoPath,
    List<FrameHashRecord> serverHashes,
  ) async {
    final List<ExtractedFrame> frames = [];
    final tempDir = await getTemporaryDirectory();
    final outputDir = Directory(
      '${tempDir.path}/extracted_frames_${DateTime.now().millisecondsSinceEpoch}',
    );
    await outputDir.create();

    debugPrint('📁 Dossier temporaire: ${outputDir.path}');

    try {
      // Extraire les frames aux timestamps correspondants
      for (int i = 0; i < serverHashes.length; i++) {
        final serverFrame = serverHashes[i];
        
        // Calculer le timestamp en secondes (frame_number * intervalle de 5s)
        // Note: frame_number commence à 1, donc on utilise (frameNumber - 1) * 5
        final timestampSeconds = (serverFrame.frameNumber - 1) * 5;
        
        debugPrint('🎞️ Frame ${serverFrame.frameNumber}: timestamp calculé = ${timestampSeconds}s');
        
        final outputPath = path.join(
          outputDir.path,
          'frame_${serverFrame.frameNumber.toString().padLeft(5, '0')}.png',
        );

        debugPrint('🎞️ Extraction frame ${serverFrame.frameNumber} à t=${timestampSeconds}s');

        // Commande FFmpeg pour extraire une frame à un timestamp précis
        // -ss: timestamp de début (avant -i pour seek rapide)
        // -i: fichier vidéo source
        // -vframes 1: extraire seulement 1 frame
        // -vf scale: redimensionner à 640x480 pour correspondre aux hashes Android
        // -pix_fmt rgb24: format RGB sans compression
        try {
          final result = await Process.run(
            'ffmpeg',
            [
              '-ss', timestampSeconds.toString(),
              '-i', videoPath,
              '-vframes', '1',
              '-vf', 'scale=640:480', // Même taille que les hashes Android
              '-pix_fmt', 'rgb24', // Format RGB pour PNG
              '-y', // Overwrite sans demander
              outputPath,
            ],
          );

          if (result.exitCode == 0) {
            final imageFile = File(outputPath);
            if (await imageFile.exists()) {
              // Lire l'image et la normaliser avant le calcul du hash
              final imageBytes = await imageFile.readAsBytes();
              
              // ✅ IMPORTANT: Normaliser l'image exactement comme sur Android
              // FFmpeg peut produire des variations légères de dimensions
              final img.Image? decoded = img.decodeImage(imageBytes);
              if (decoded == null) {
                debugPrint('❌ Frame ${serverFrame.frameNumber}: Failed to decode image');
                continue;
              }
              
              // Redimensionner à exactement 640x480 pour correspondance parfaite
              final img.Image resized = img.copyResize(
                decoded,
                width: 640,
                height: 480,
                interpolation: img.Interpolation.linear,
              );
              
              // Encoder en PNG (même format que sur Android)
              final normalizedBytes = Uint8List.fromList(img.encodePng(resized));
              
              // Calculer le dHash sur l'image normalisée
              final dhash = PerceptualHashService.calculateDHash(normalizedBytes);
              
              frames.add(ExtractedFrame(
                frameNumber: serverFrame.frameNumber,
                path: outputPath,
                hash: dhash, // dHash au lieu de SHA-256
              ));
              debugPrint('✅ Frame ${serverFrame.frameNumber}: extraite et dHash calculé (${resized.width}x${resized.height})');
            } else {
              debugPrint('❌ Frame ${serverFrame.frameNumber}: fichier non créé');
            }
          } else {
            debugPrint('❌ Frame ${serverFrame.frameNumber}: échec FFmpeg (code: ${result.exitCode})');
            if (result.stderr.toString().isNotEmpty) {
              debugPrint('   Erreur: ${result.stderr}');
            }
          }
        } catch (e) {
          debugPrint('❌ Erreur Process.run pour frame ${serverFrame.frameNumber}: $e');
        }
      }
    } catch (e) {
      debugPrint('❌ Erreur extraction frames: $e');
    }

    return frames;
  }

  /// Calcule le hash SHA-256 d'un fichier image
  Future<String> _calculateImageHash(File imageFile) async {
    final bytes = await imageFile.readAsBytes();
    final hash = sha256.convert(bytes);
    return hash.toString();
  }

  /// Compare les hash extraits avec les hash serveur (avec dHash perceptuel)
  /// [similarityThreshold]: Seuil minimum de similarité pour considérer une frame comme authentique
  Future<VideoVerificationResult> _compareHashes(
    List<FrameHashRecord> serverHashes,
    List<ExtractedFrame> extractedFrames,
    double similarityThreshold,
  ) async {
    final result = VideoVerificationResult();
    result.totalFrames = serverHashes.length;
    result.similarityThreshold = (similarityThreshold * 100).toInt();

    int authenticFrames = 0;
    int fraudulentFrames = 0;
    int missingFrames = 0;
    List<double> similarities = [];

    for (final serverHash in serverHashes) {
      // Trouver la frame correspondante
      final extractedFrame = extractedFrames.firstWhere(
        (f) => f.frameNumber == serverHash.frameNumber,
        orElse: () => ExtractedFrame(frameNumber: -1, path: '', hash: ''),
      );

      if (extractedFrame.frameNumber == -1) {
        // Frame manquante dans la vidéo fournie
        missingFrames++;
        result.missingFrames.add(serverHash.frameNumber);
        debugPrint('❌ Frame ${serverHash.frameNumber}: MANQUANTE');
      } else {
        // Comparer dHash avec similarité (tolérance compression vidéo)
        final similarity = PerceptualHashService.compareDHashes(
          serverHash.hash,
          extractedFrame.hash,
        );
        similarities.add(similarity);
        final similarityPercent = (similarity * 100).toInt();
        
        // Utiliser le seuil passé en paramètre
        if (similarity >= similarityThreshold) {
          // Hash similaire - frame authentique malgré compression
          authenticFrames++;
          result.verifiedFrames.add(serverHash.frameNumber);
          debugPrint('✅ Frame ${serverHash.frameNumber}: AUTHENTIQUE (similarité: $similarityPercent% >= ${(similarityThreshold*100).toInt()}%)');
        } else {
          // Hash trop différent - frame modifiée
          fraudulentFrames++;
          result.tamperedFrames.add(serverHash.frameNumber);
          debugPrint('⚠️ Frame ${serverHash.frameNumber}: DIFFÉRENTE (similarité: $similarityPercent% < ${(similarityThreshold*100).toInt()}%)');
          debugPrint('   Serveur: ${serverHash.hash}');
          debugPrint('   Vidéo:   ${extractedFrame.hash}');
        }
      }
    }

    result.authenticFramesCount = authenticFrames;
    result.fraudulentFramesCount = fraudulentFrames + missingFrames;
    
    // Calculer la similarité moyenne
    if (similarities.isNotEmpty) {
      result.averageSimilarity = (similarities.reduce((a, b) => a + b) / similarities.length * 100).toInt();
    }

    // Calculer le taux d'authenticité
    final authenticityRate = authenticFrames / serverHashes.length;
    result.authenticityPercentage = (authenticityRate * 100).toInt();

    // Déterminer le verdict basé sur le taux de frames authentiques
    if (authenticityRate >= 0.80) {
      result.isAuthentic = true;
      result.verdict = '✅ AUTHENTIQUE: ${result.authenticityPercentage}% des frames correspondent (seuil: ${(similarityThreshold*100).toInt()}%, similarité moyenne: ${result.averageSimilarity}%)';
    } else if (authenticityRate >= 0.50) {
      result.isAuthentic = false;
      result.verdict = '⚠️ SUSPECT: Seulement ${result.authenticityPercentage}% des frames correspondent (similarité moyenne: ${result.averageSimilarity}%)';
    } else {
      result.isAuthentic = false;
      result.verdict = '❌ FRAUDE: ${result.authenticityPercentage}% des frames correspondent - Vidéo probablement falsifiée';
    }

    debugPrint('📊 === RÉSULTAT FINAL ===');
    debugPrint('✅ Frames authentiques: $authenticFrames');
    debugPrint('❌ Frames différentes: $fraudulentFrames');
    debugPrint('⚠️ Frames manquantes: $missingFrames');
    debugPrint('📈 Taux d\'authenticité: ${result.authenticityPercentage}%');
    debugPrint('📊 Similarité moyenne: ${result.averageSimilarity}%');
    debugPrint('🎯 Seuil utilisé: ${result.similarityThreshold}%');
    debugPrint('⚖️ Verdict: ${result.verdict}');

    return result;
  }
}

/// Résultat de la vérification vidéo
class VideoVerificationResult {
  bool isAuthentic = false;
  int totalFrames = 0;
  int authenticFramesCount = 0;
  int fraudulentFramesCount = 0;
  int authenticityPercentage = 0;
  int averageSimilarity = 0; // Similarité moyenne entre frames
  int similarityThreshold = 0; // Seuil de similarité utilisé
  String verificationMode = 'CAPTURE'; // CAPTURE ou STRICT
  List<int> verifiedFrames = [];
  List<int> tamperedFrames = [];
  List<int> missingFrames = [];
  String verdict = '';
  String? errorMessage;

  Map<String, dynamic> toJson() => {
        'isAuthentic': isAuthentic,
        'totalFrames': totalFrames,
        'authenticFramesCount': authenticFramesCount,
        'fraudulentFramesCount': fraudulentFramesCount,
        'authenticityPercentage': authenticityPercentage,
        'averageSimilarity': averageSimilarity,
        'similarityThreshold': similarityThreshold,
        'verificationMode': verificationMode,
        'verifiedFrames': verifiedFrames,
        'tamperedFrames': tamperedFrames,
        'missingFrames': missingFrames,
        'verdict': verdict,
        'errorMessage': errorMessage,
      };
}

/// Hash d'une frame enregistré sur le serveur
class FrameHashRecord {
  final int frameNumber;
  final String hash;
  final DateTime timestamp;
  final int width;
  final int height;

  FrameHashRecord({
    required this.frameNumber,
    required this.hash,
    required this.timestamp,
    required this.width,
    required this.height,
  });

  factory FrameHashRecord.fromJson(Map<String, dynamic> json) {
    return FrameHashRecord(
      frameNumber: json['frame_number'] as int,
      hash: json['hash'] as String,
      timestamp: DateTime.parse(json['timestamp'] as String),
      width: json['width'] as int,
      height: json['height'] as int,
    );
  }
}

/// Frame extraite d'une vidéo
class ExtractedFrame {
  final int frameNumber;
  final String path;
  final String hash;

  ExtractedFrame({
    required this.frameNumber,
    required this.path,
    required this.hash,
  });
}
