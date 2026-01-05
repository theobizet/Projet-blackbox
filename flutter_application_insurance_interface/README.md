# Flutter Application Insurance Interface

Interface Flutter pour visualiser et vérifier les frames dashcam envoyées depuis l'application blackbox.

## 🎯 Fonctionnalités

- **Visualisation des frames** : Liste tous les frames capturés par les dashcams
- **Intégration Supabase** : Récupère automatiquement les frames depuis la base de données
- **Filtrage par appareil** : Filtre les frames par device_id
- **Détails complets** : Affiche toutes les informations (hash, dimensions, timestamps, etc.)
- **Décodage manuel** : Permet aussi de décoder des hash manuellement
- **Gestion** : Suppression de frames

## 📁 Structure du projet

```
lib/
├── main.dart                           # Point d'entrée de l'application
├── config/
│   └── supabase_config.dart           # Configuration Supabase
├── models/
│   ├── decoded_data.dart              # Modèle de données décodées (décodage manuel)
│   └── hash_record.dart               # Modèle pour les frames de la table Supabase
├── screens/
│   ├── hash_decoder_screen.dart       # Interface principale avec navigation
│   └── hash_list_screen.dart          # Liste des frames depuis Supabase
└── services/
    ├── hash_decoder_service.dart      # Service de décodage manuel
    └── supabase_service.dart          # Service Supabase
```

## ⚙️ Configuration

**IMPORTANT**: Avant de lancer l'application, configurez la clé Supabase.

Consultez le fichier `CONFIG.md` pour les instructions détaillées.

### Configuration rapide

1. Récupérez votre clé Supabase anon depuis le dashboard ou le projet blackbox
2. Lancez l'application avec:
   ```bash
   flutter run --dart-define=SUPABASE_KEY=votre_clé_supabase
   ```

## 🚀 Utilisation

### Onglet "Supabase" (Principal)
1. Visualisez la liste des frames capturés
2. Filtrez par appareil (device_id)
3. Cliquez sur un frame pour voir tous les détails
4. Supprimez les frames si nécessaire

### Onglet "Manuel"
1. Collez un hash encodé en Base64
2. Cliquez sur "Décoder" pour voir le contenu

## 🔗 Connexion avec le projet BlackBox

Les hash peuvent être :
- Encodés en Base64 contenant du JSON
- Directement en JSON

Exemple de données décodées :
```json
{
  "type": "insurance_claim",
  "timestamp": "2025-12-08T10:30:00Z",
  "userId": "12345",
  "documentId": "DOC-789",
  "action": "submit"
}
```

## Installation

```bash
flutter pub get
flutter run
```
