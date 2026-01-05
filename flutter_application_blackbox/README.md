# 📹 Dashcam BlackBox Application

Une application Flutter de dashcam qui enregistre des vidéos et les télécharge automatiquement sur Supabase.

---

## ⚡ DÉMARRAGE ULTRA-RAPIDE

### Option 1 : Lancement Automatique (Recommandé)
```powershell
.\START.ps1
```
Attendez 2-3 minutes et c'est parti ! 🚀

### Option 2 : Lancement Manuel (2 étapes)

**Terminal 1 - Lancer l'émulateur :**
```powershell
flutter emulators --launch Pixel_3a_API_34_extension_level_7_x86_64
```
⏳ Attendez 1-2 minutes

**Terminal 2 - Lancer l'app :**
```powershell
.\run_android_quick.ps1
```

**📖 Guide Détaillé :** Consultez `QUICK_LAUNCH.md`

---

## 🚀 Démarrage Rapide

### Prérequis
- Flutter SDK installé
- Compte Supabase configuré
- Appareil Android/iOS ou émulateur avec caméra

### Installation

1. **Cloner et installer les dépendances**
```bash
flutter pub get
```

2. **Configurer Supabase**
   - Créez un bucket `dashcam-videos` dans Supabase Storage
   - Créez la table `video_uploads` (voir SETUP.md)
   - Récupérez votre clé anonyme publique

3. **Lancer l'application**

**Sur Windows PowerShell :**
```powershell
flutter run --dart-define=SUPABASE_KEY=votre_cle_ici
```

**Sur macOS/Linux :**
```bash
flutter run --dart-define=SUPABASE_KEY=votre_cle_ici
```

## 📋 Configuration Détaillée

Consultez [SETUP.md](SETUP.md) pour les instructions complètes de configuration Supabase.

## 🎯 Fonctionnalités

- 📹 Enregistrement vidéo haute qualité
- ☁️ Upload automatique vers Supabase
- 📱 Interface simple et intuitive
- 🔒 Gestion sécurisée des permissions
- 📊 Liste des vidéos enregistrées
- ⏱️ Horodatage automatique

## 🏗️ Architecture

```
lib/
├── main.dart                           # Point d'entrée
├── screens/
│   └── dashcam_screen.dart            # Écran principal
├── services/
│   ├── camera_service.dart            # Gestion de la caméra
│   └── upload_service.dart            # Upload vers Supabase
└── widgets/
    ├── camera_preview_widget.dart     # Aperçu caméra
    └── recording_controls.dart        # Contrôles d'enregistrement
```

## 🔧 Technologies Utilisées

- **Flutter** - Framework mobile
- **Supabase** - Backend et stockage
- **Camera Plugin** - Accès caméra
- **Permission Handler** - Gestion permissions

## 📝 Utilisation

1. Lancez l'application
2. Accordez les permissions caméra et microphone
3. Appuyez sur le bouton rouge pour démarrer l'enregistrement
4. Appuyez à nouveau pour arrêter
5. Choisissez d'uploader immédiatement ou plus tard
6. Accédez à vos vidéos via l'icône bibliothèque

## ⚙️ Configuration Supabase

### Storage Bucket
- Nom: `dashcam-videos`
- Type: Privé
- MIME types autorisés: video/mp4, video/quicktime

### Table video_uploads
```sql
CREATE TABLE video_uploads (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  file_name TEXT NOT NULL,
  url TEXT NOT NULL,
  file_size BIGINT,
  uploaded_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);
```

## 🔒 Sécurité

- Clé API passée via variables d'environnement
- Row Level Security activé
- Bucket de stockage privé

## 🐛 Problèmes Connus

Si vous rencontrez des problèmes :
1. Vérifiez que toutes les permissions sont accordées
2. Vérifiez votre configuration Supabase
3. Exécutez `flutter clean` puis `flutter pub get`

## 📄 Licence

Ce projet est un exemple éducatif.

## 👤 Auteur

Développé avec Flutter et Supabase

