# Configuration pour l'interface d'assurance

## IMPORTANT: Clé Supabase

Pour que l'application fonctionne, vous devez définir la clé Supabase.

### Option 1: Variable d'environnement (Recommandé)
```bash
flutter run --dart-define=SUPABASE_KEY=votre_clé_supabase_anon
```

### Option 2: Modification temporaire du fichier config
Éditez `lib/config/supabase_config.dart` et remplacez la ligne:
```dart
defaultValue: '', // IMPORTANT: Définissez votre clé ici
```
par:
```dart
defaultValue: 'votre_clé_supabase_anon',
```

⚠️ **Ne committez jamais votre clé Supabase dans Git !**

### Récupérer la clé Supabase

La clé est la même que celle utilisée dans le projet `flutter_application_blackbox`.

Vous pouvez la trouver:
1. Dans le dashboard Supabase → Settings → API → anon/public key
2. Dans le fichier de configuration du projet blackbox

## Structure de la base de données

L'application se connecte à la table `frames` qui contient:
- `id` (int) - Identifiant unique
- `device_id` (text) - ID de l'appareil
- `session_id` (text) - ID de la session d'enregistrement
- `frame_number` (int) - Numéro de la frame dans la session
- `hash` (text) - Hash SHA-256 de l'image
- `local_path` (text) - Chemin local de l'image sur l'appareil
- `width` (int) - Largeur de l'image
- `height` (int) - Hauteur de l'image
- `format` (text) - Format de l'image (JPEG, PNG, etc.)
- `timestamp` (timestamptz) - Date et heure de capture
- `uploaded_at` (timestamptz) - Date et heure d'upload

## Lancement de l'application

```bash
# Avec la variable d'environnement
flutter run --dart-define=SUPABASE_KEY=votre_clé

# Ou si vous avez modifié le fichier config
flutter run
```
