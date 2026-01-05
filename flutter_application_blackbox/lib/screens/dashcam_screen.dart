import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/dashcam_service.dart';
import '../services/video_cleanup_service.dart';

/// Écran principal de la dashcam
/// Implémente les 6 consignes:
/// 1. ✅ Upload des hashes au serveur
/// 2. ✅ Acquisition dynamique de frames (toutes les 5s)
/// 3. ✅ Génération des hashes (dHash perceptuel)
/// 4. ✅ Support vérification intégrité
/// 5. ✅ Gestion coupures réseau (queue SQLite)
/// 6. ✅ Suppression auto après 2h
class DashcamScreen extends StatefulWidget {
  const DashcamScreen({super.key});

  @override
  State<DashcamScreen> createState() => _DashcamScreenState();
}

class _DashcamScreenState extends State<DashcamScreen> {
  CameraController? _cameraController;
  DashcamService? _dashcamService;
  final VideoCleanupService _cleanupService = VideoCleanupService();
  
  bool _isInitialized = false;
  bool _isRecording = false;
  String _statusMessage = 'Initialisation...';
  
  // Stats de la session
  String? _sessionId;
  int _framesCaptured = 0;
  int _framesUploaded = 0;
  int _framesPending = 0;

  @override
  void initState() {
    super.initState();
    _initializeApp();
  }

  Future<void> _initializeApp() async {
    setState(() => _statusMessage = 'Demande des permissions...');

    // Permission caméra
    final cameraStatus = await Permission.camera.request();
    if (!cameraStatus.isGranted) {
      setState(() => _statusMessage = '❌ Permission caméra refusée');
      return;
    }

    // Permission stockage (pour sauvegarder les vidéos)
    if (await Permission.manageExternalStorage.isRestricted) {
      await Permission.manageExternalStorage.request();
    } else {
      await Permission.storage.request();
    }

    setState(() => _statusMessage = 'Initialisation caméra...');

    // Initialiser la caméra
    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      setState(() => _statusMessage = '❌ Aucune caméra trouvée');
      return;
    }

    _cameraController = CameraController(
      cameras[0], // Caméra arrière
      ResolutionPreset.high,
      enableAudio: false,
    );

    await _cameraController!.initialize();

    setState(() => _statusMessage = 'Initialisation du service...');

    // Initialiser le service dashcam
    _dashcamService = DashcamService();
    _dashcamService!.onStatusUpdate = (status) {
      if (mounted) setState(() => _statusMessage = status);
    };
    _dashcamService!.onStatsUpdate = (stats) {
      if (mounted) {
        setState(() {
          _sessionId = stats['sessionId'];
          _framesCaptured = stats['frameNumber'] ?? 0;
          _framesUploaded = stats['uploadedFrames'] ?? 0;
          _framesPending = stats['pendingFrames'] ?? 0;
        });
      }
    };

    await _dashcamService!.initialize();
    
    // Démarrer le nettoyage automatique (Consigne #6)
    _cleanupService.startAutoCleanup();

    setState(() {
      _isInitialized = true;
      _statusMessage = '✅ Prêt à enregistrer';
    });
  }

  Future<void> _toggleRecording() async {
    if (!_isInitialized) return;

    if (_isRecording) {
      await _dashcamService!.stopRecording(_cameraController!);
      setState(() => _isRecording = false);
    } else {
      await _dashcamService!.startRecording(_cameraController!);
      setState(() => _isRecording = true);
    }
  }

  @override
  void dispose() {
    _cleanupService.stopAutoCleanup();
    _dashcamService?.dispose();
    _cameraController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: const Text('🚗 Dashcam', style: TextStyle(color: Colors.white)),
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Prévisualisation caméra
            Expanded(
              flex: 3,
              child: _cameraController?.value.isInitialized ?? false
                  ? Stack(
                      children: [
                        CameraPreview(_cameraController!),
                        // Indicateur d'enregistrement
                        if (_isRecording)
                          Positioned(
                            top: 16,
                            left: 16,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.red,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.fiber_manual_record, color: Colors.white, size: 12),
                                  SizedBox(width: 6),
                                  Text('REC', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                          ),
                        // Session ID
                        if (_sessionId != null)
                          Positioned(
                            top: 16,
                            right: 16,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                'Session: ${_sessionId!.substring(8, 21)}',
                                style: const TextStyle(color: Colors.white70, fontSize: 10),
                              ),
                            ),
                          ),
                      ],
                    )
                  : Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const CircularProgressIndicator(color: Colors.white),
                          const SizedBox(height: 16),
                          Text(_statusMessage, style: const TextStyle(color: Colors.white)),
                        ],
                      ),
                    ),
            ),

            // Panneau de contrôle
            Container(
              color: Colors.grey[900],
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  // Statistiques
                  if (_isRecording || _framesCaptured > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _buildStat('Frames', '$_framesCaptured', Colors.blue),
                          _buildStat('Uploadés', '$_framesUploaded', Colors.green),
                          _buildStat('En attente', '$_framesPending', 
                            _framesPending > 0 ? Colors.orange : Colors.grey),
                        ],
                      ),
                    ),

                  // Bouton principal
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: ElevatedButton.icon(
                      onPressed: _isInitialized ? _toggleRecording : null,
                      icon: Icon(_isRecording ? Icons.stop : Icons.videocam, size: 28),
                      label: Text(
                        _isRecording ? 'ARRÊTER' : 'DÉMARRER',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _isRecording ? Colors.red : Colors.green,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),

                  const SizedBox(height: 12),

                  // Status
                  Text(
                    _statusMessage,
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                    textAlign: TextAlign.center,
                  ),
                  
                  const SizedBox(height: 8),
                  
                  // Info consignes
                  const Text(
                    '📡 Hashes uploadés automatiquement • 🔄 Sync hors-ligne • 🗑️ Auto-suppression 2h',
                    style: TextStyle(color: Colors.white38, fontSize: 10),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStat(String label, String value, Color color) {
    return Column(
      children: [
        Text(label, style: const TextStyle(color: Colors.white54, fontSize: 11)),
        const SizedBox(height: 4),
        Text(value, style: TextStyle(color: color, fontSize: 20, fontWeight: FontWeight.bold)),
      ],
    );
  }
}
