import 'dart:typed_data';
import 'package:image/image.dart' as img;

/// Service de hashing perceptuel pour comparer des images malgré compression/décompression
/// 
/// Utilise l'algorithme aHash (Average Hash) qui est plus tolérant aux
/// différences de décodeurs vidéo (video_thumbnail vs FFmpeg)
/// 
/// aHash est robuste aux:
/// - Redimensionnements
/// - Changements de luminosité/contraste  
/// - Compression JPEG/H.264
/// - Différences de décodeurs vidéo
class PerceptualHashService {
  /// Calcule le aHash d'une image (64-bit hash perceptuel)
  /// 
  /// aHash (Average Hash) compare chaque pixel à la moyenne globale
  /// Ce hash est plus tolérant que dHash pour les différences de décodeurs
  /// 
  /// Paramètres:
  /// - imageBytes: Les bytes de l'image (JPEG, PNG, etc.)
  /// 
  /// Retourne:
  /// - String hexadécimal du hash (16 caractères)
  static String calculateDHash(Uint8List imageBytes) {
    // 1. Décoder l'image
    final image = img.decodeImage(imageBytes);
    if (image == null) {
      throw Exception('Impossible de décoder l\'image');
    }
    
    // 2. Redimensionner à 8x8 pixels pour aHash
    final resized = img.copyResize(image, width: 8, height: 8);
    
    // 3. Convertir en niveaux de gris
    final grayscale = img.grayscale(resized);
    
    // 4. Calculer la moyenne des pixels
    int totalLuminance = 0;
    for (int y = 0; y < 8; y++) {
      for (int x = 0; x < 8; x++) {
        final pixel = grayscale.getPixel(x, y);
        totalLuminance += pixel.r.toInt();
      }
    }
    final averageLuminance = totalLuminance / 64;
    
    // 5. Générer le hash: 1 si pixel > moyenne, 0 sinon
    int hash = 0;
    int bitPosition = 0;
    
    for (int y = 0; y < 8; y++) {
      for (int x = 0; x < 8; x++) {
        final pixel = grayscale.getPixel(x, y);
        final luminance = pixel.r.toInt();
        
        // Si pixel > moyenne, mettre bit à 1
        if (luminance > averageLuminance) {
          hash |= (1 << bitPosition);
        }
        
        bitPosition++;
      }
    }
    
    // 6. Convertir en hexadécimal (64 bits = 16 caractères hex max)
    final hexString = hash.toRadixString(16).padLeft(16, '0');
    // S'assurer qu'on a exactement 16 caractères (tronquer si nécessaire)
    return hexString.length > 16 ? hexString.substring(hexString.length - 16) : hexString;
  }
  
  /// Compare deux dHash et retourne le taux de similarité (0.0 à 1.0)
  /// 
  /// Utilise la distance de Hamming pour compter les bits différents
  /// 
  /// Paramètres:
  /// - hash1: Premier hash (hexadécimal)
  /// - hash2: Deuxième hash (hexadécimal)
  /// 
  /// Retourne:
  /// - double: Similarité de 0.0 (totalement différent) à 1.0 (identique)
  static double compareDHashes(String hash1, String hash2) {
    // Convertir hex en entier
    final int1 = int.parse(hash1, radix: 16);
    final int2 = int.parse(hash2, radix: 16);
    
    // Calculer XOR (bits différents)
    final xor = int1 ^ int2;
    
    // Compter le nombre de bits à 1 (distance de Hamming)
    int hammingDistance = 0;
    int temp = xor;
    while (temp > 0) {
      hammingDistance += temp & 1;
      temp >>= 1;
    }
    
    // Convertir en similarité (64 bits max)
    final similarity = 1.0 - (hammingDistance / 64.0);
    return similarity;
  }
  
  /// Détermine si deux images sont considérées comme similaires
  /// 
  /// Seuil typique: 0.90 (90% de similarité)
  /// - Images identiques: ~1.00 (100%)
  /// - Images compressées: ~0.95-0.98 (95-98%)
  /// - Images modifiées: <0.90 (moins de 90%)
  /// 
  /// Paramètres:
  /// - hash1: Premier hash
  /// - hash2: Deuxième hash
  /// - threshold: Seuil de similarité minimum (par défaut 0.90)
  /// 
  /// Retourne:
  /// - bool: true si les images sont similaires
  static bool areSimilar(String hash1, String hash2, {double threshold = 0.90}) {
    final similarity = compareDHashes(hash1, hash2);
    return similarity >= threshold;
  }
}
