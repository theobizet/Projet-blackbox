import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../services/video_verification_service.dart';

/// Écran de vérification d'authenticité vidéo
/// Permet à l'assureur de vérifier qu'une vidéo fournie par l'assuré est authentique
class VideoVerificationScreen extends StatefulWidget {
  const VideoVerificationScreen({super.key});

  @override
  State<VideoVerificationScreen> createState() => _VideoVerificationScreenState();
}

class _VideoVerificationScreenState extends State<VideoVerificationScreen> {
  final _verificationService = VideoVerificationService();
  final _sessionIdController = TextEditingController();
  
  bool _isVerifying = false;
  bool _useCaptureMode = true; // Mode par défaut: capture dynamique
  VideoVerificationResult? _result;
  String? _selectedVideoPath;

  @override
  void dispose() {
    _sessionIdController.dispose();
    super.dispose();
  }

  Future<void> _selectVideo() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.video,
        dialogTitle: 'Sélectionnez la vidéo à vérifier',
      );

      if (result != null && result.files.single.path != null) {
        setState(() {
          _selectedVideoPath = result.files.single.path!;
        });
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('📹 Vidéo sélectionnée: ${result.files.single.name}'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('❌ Erreur sélection vidéo: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _verifyVideo() async {
    if (_selectedVideoPath == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⚠️ Veuillez sélectionner une vidéo'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    if (_sessionIdController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⚠️ Veuillez entrer l\'ID de session'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() {
      _isVerifying = true;
      _result = null;
    });

    try {
      final result = await _verificationService.verifyVideo(
        videoPath: _selectedVideoPath!,
        sessionId: _sessionIdController.text.trim(),
        useCaptureMode: _useCaptureMode,
      );

      setState(() {
        _result = result;
        _isVerifying = false;
      });
    } catch (e) {
      setState(() {
        _isVerifying = false;
      });
      
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('❌ Erreur vérification: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('🔍 Vérification Vidéo'),
        backgroundColor: Colors.deepPurple,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Instructions
            Card(
              color: Colors.blue.shade50,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.info_outline, color: Colors.blue.shade700),
                        const SizedBox(width: 8),
                        Text(
                          'Comment ça marche ?',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.blue.shade700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      '1. L\'assuré vous fournit une vidéo (clé USB, email, etc.)\n'
                      '2. Entrez l\'ID de session de l\'enregistrement\n'
                      '3. Sélectionnez le fichier vidéo\n'
                      '4. Lancez la vérification\n'
                      '5. Le système compare les frames de la vidéo avec les hash enregistrés',
                      style: TextStyle(fontSize: 14),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Session ID
            TextField(
              controller: _sessionIdController,
              decoration: const InputDecoration(
                labelText: 'ID de Session',
                hintText: 'session_1234567890',
                prefixIcon: Icon(Icons.fingerprint),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            
            // Mode de vérification
            Card(
              color: Colors.amber.shade50,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.settings, color: Colors.amber.shade700),
                        const SizedBox(width: 8),
                        Text(
                          'Mode de vérification',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.amber.shade700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      title: Text(_useCaptureMode 
                        ? 'Mode CAPTURE (seuil 40%)' 
                        : 'Mode STRICT (seuil 90%)'),
                      subtitle: Text(_useCaptureMode
                        ? 'Hashes capturés pendant l\'enregistrement (JPEG vs H.264)'
                        : 'Hashes générés depuis la même vidéo'),
                      value: _useCaptureMode,
                      onChanged: (value) => setState(() => _useCaptureMode = value),
                      activeColor: Colors.deepPurple,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Sélection vidéo
            Card(
              child: ListTile(
                leading: const Icon(Icons.video_file, color: Colors.deepPurple),
                title: Text(
                  _selectedVideoPath == null
                      ? 'Aucune vidéo sélectionnée'
                      : 'Vidéo sélectionnée',
                ),
                subtitle: _selectedVideoPath != null
                    ? Text(
                        _selectedVideoPath!.split('/').last,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    : null,
                trailing: ElevatedButton.icon(
                  onPressed: _selectVideo,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Parcourir'),
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Bouton vérification
            ElevatedButton.icon(
              onPressed: _isVerifying ? null : _verifyVideo,
              icon: _isVerifying
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.verified_user),
              label: Text(_isVerifying ? 'Vérification en cours...' : 'Vérifier la vidéo'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.all(16),
                backgroundColor: Colors.deepPurple,
                foregroundColor: Colors.white,
                textStyle: const TextStyle(fontSize: 16),
              ),
            ),
            const SizedBox(height: 24),

            // Résultats
            if (_result != null) _buildResultCard(),
          ],
        ),
      ),
    );
  }

  Widget _buildResultCard() {
    if (_result == null) return const SizedBox.shrink();

    final isAuthentic = _result!.isAuthentic;
    final color = isAuthentic ? Colors.green : Colors.red;

    return Card(
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Verdict principal
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: color.withOpacity(0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: color, width: 2),
              ),
              child: Row(
                children: [
                  Icon(
                    isAuthentic ? Icons.check_circle : Icons.error,
                    color: color,
                    size: 48,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _result!.verdict,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: color,
                          ),
                        ),
                        if (_result!.errorMessage != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _result!.errorMessage!,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Statistiques détaillées
            if (_result!.totalFrames > 0) ...[
              const Text(
                'Détails de la vérification:',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              _buildStatRow(
                'Total frames',
                '${_result!.totalFrames}',
                Icons.video_library,
                Colors.blue,
              ),
              _buildStatRow(
                'Frames authentiques',
                '${_result!.authenticFramesCount}',
                Icons.check_circle,
                Colors.green,
              ),
              _buildStatRow(
                'Frames frauduleuses',
                '${_result!.fraudulentFramesCount}',
                Icons.error,
                Colors.red,
              ),
              _buildStatRow(
                'Similarité moyenne',
                '${_result!.averageSimilarity}%',
                Icons.compare,
                Colors.purple,
              ),
              _buildStatRow(
                'Seuil utilisé',
                '${_result!.similarityThreshold}%',
                Icons.tune,
                Colors.orange,
              ),
              _buildStatRow(
                'Mode vérification',
                _result!.verificationMode,
                Icons.settings,
                Colors.blueGrey,
              ),
              _buildStatRow(
                'Taux d\'authenticité',
                '${_result!.authenticityPercentage}%',
                Icons.pie_chart,
                color,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStatRow(String label, String value, IconData icon, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 14),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
