import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:camera/camera.dart';
import 'screens/dashcam_screen.dart';

const supabaseUrl = String.fromEnvironment('SUPABASE_URL', defaultValue: 'https://rfxoywpjafvwbdopsvmh.supabase.co');
const supabaseKey = String.fromEnvironment('SUPABASE_KEY', defaultValue: '');

// Variable globale pour stocker les caméras disponibles
late List<CameraDescription> cameras;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Initialiser Supabase
  await Supabase.initialize(
    url: supabaseUrl,
    anonKey: supabaseKey,
  );
  
  // Obtenir les caméras disponibles
  try {
    cameras = await availableCameras();
  } catch (e) {
    cameras = [];
    debugPrint('Erreur lors de la récupération des caméras: $e');
  }
  
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Dashcam BlackBox',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blue,
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blue,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      themeMode: ThemeMode.system,
      home: const DashcamScreen(),
    );
  }
}
