import 'package:supabase_flutter/supabase_flutter.dart';

/// Service Supabase simplifié pour la vérification d'intégrité (Consigne #4)
class SupabaseService {
  static SupabaseService? _instance;
  static SupabaseService get instance {
    _instance ??= SupabaseService._internal();
    return _instance!;
  }

  SupabaseService._internal();

  SupabaseClient get client => Supabase.instance.client;

  // Configuration (passée via --dart-define ou variables d'environnement)
  static const String _supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://rfxoywpjafvwbdopsvmh.supabase.co',
  );
  static const String _supabaseKey = String.fromEnvironment(
    'SUPABASE_KEY',
    defaultValue: '',
  );

  /// Initialise Supabase
  static Future<void> initialize() async {
    await Supabase.initialize(
      url: _supabaseUrl,
      anonKey: _supabaseKey,
    );
  }

  /// Récupère les frames par session_id (pour vérification)
  Future<List<Map<String, dynamic>>> getFramesBySession(String sessionId) async {
    try {
      final response = await client
          .from('frames')
          .select()
          .eq('session_id', sessionId)
          .order('frame_number', ascending: true);

      return List<Map<String, dynamic>>.from(response);
    } catch (e) {
      throw Exception('Erreur lors de la récupération des frames: $e');
    }
  }

  /// Récupère toutes les sessions uniques
  Future<List<String>> getAllSessions() async {
    try {
      final response = await client
          .from('frames')
          .select('session_id, timestamp')
          .order('timestamp', ascending: false);

      final sessions = (response as List)
          .map((item) => item['session_id'] as String)
          .toSet()
          .toList();

      return sessions;
    } catch (e) {
      throw Exception('Erreur lors de la récupération des sessions: $e');
    }
  }

  /// Récupère le nombre de frames pour une session
  Future<int> getFrameCount(String sessionId) async {
    try {
      final response = await client
          .from('frames')
          .select('id')
          .eq('session_id', sessionId);

      return (response as List).length;
    } catch (e) {
      return 0;
    }
  }
}
