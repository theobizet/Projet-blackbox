# Solution Finale : Extraction de Frames Post-Enregistrement

## 🔍 Problème Identifié

Les hashes ne correspondent pas (45-51% similarité) car :
- **Pendant l'enregistrement** : Frames capturées depuis le flux caméra (JPEG)
- **Vidéo finale** : Encodée en H.264/MP4 par le plugin
- **Lors de la vérification** : Frames extraites du H.264/MP4

Les pixels sont différents même avec dHash perceptuel !

## ✅ Solution Proposée

**Extraire les frames DEPUIS LA VIDÉO FINALE enregistrée**, pas pendant l'enregistrement.

### Approche 1 : FFmpeg sur Android ❌
- `ffmpeg_kit_flutter_min` : Discontinued + erreur de dépendance
- `flutter_ffmpeg` : Discontinued + erreur de namespace

### Approche 2 : Hybrid Solution ✅

**Sur le Dashcam (Android)** :
1. Enregistrer la vidéo normalement
2. Sauvegarder la vidéo localement
3. **NE PAS uploader les hashes immédiatement**
4. L'utilisateur devra utiliser l'app Windows/PC pour extraire et uploader

**Workflow** :
1. Dashcam enregistre → Vidéo sauvegardée
2. Utilisateur copie vidéo sur PC
3. Sur PC (app Insurance) : 
   - Extraire frames avec FFmpeg (disponible)
   - Calculer dHash
   - Uploader les hashes au serveur
4. Vérification plus tard : mêmes frames, mêmes hashes ✅

## 🎯 Avantages

1. **Correspondance parfaite** : Mêmes frames source = mêmes hashes
2. **Pas de FFmpeg Android** : Évite les packages discontinued
3. **Simple** : Utilise FFmpeg seulement où disponible (Windows/PC)

## 📝 Changements Nécessaires

### Dashcam App
- Supprimer l'extraction/upload de hashes
- Seulement enregistrer et sauvegarder vidéo
- Interface pour indiquer "Copiez la vidéo sur PC pour finaliser"

### Insurance App (PC)
- Ajouter fonction "Register New Video"
- Extraire frames + calculer hash + uploader
- Ensuite faire la vérification normale

## 🚀 Implémentation

Voulez-vous que j'implémente cette solution hybride ?
