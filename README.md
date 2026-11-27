# Timeez

Minuteur de focus (Pomodoro, puis Flowmodoro) pour iPhone, iPad, Mac et Apple Watch,
avec synchronisation en temps réel entre tous tes appareils via iCloud.

## Ce qui est en place (v0.1)

- **Pomodoro classique** : focus 25 min, petite pause 5 min, grande pause 15 min tous les 4 focus (réglable).
- **Une seule interface SwiftUI** partagée par l'iPhone, l'iPad, le Mac et l'Apple Watch.
- **Synchronisation temps réel** via CloudKit : démarre sur le Mac, mets en pause depuis la montre.
- **Réglages synchronisés** via iCloud (clé-valeur).
- **Notification locale** à la fin de chaque phase, même app fermée.
- Esthétique minimaliste et chaleureuse : crème, terracotta (focus), sauge (pause), mode sombre.

## Structure

```
Packages/TimeezKit/          Cœur partagé (Swift Package)
  Sources/TimeezKit/Core/    Modèle, moteur pur, stratégie Pomodoro, store
  Sources/TimeezKit/Sync/    Synchronisation CloudKit (CKSyncEngine)
  Sources/TimeezKit/UI/      Écrans SwiftUI + thème
  Tests/                     Tests unitaires du moteur
App/Shared/                  App iPhone/iPad + Mac
App/Watch/                   App Apple Watch
App/Config/                  Entitlements (iCloud, push)
project.yml                  Définition du projet Xcode (XcodeGen)
docs/architecture.md         Choix techniques et place du Flowmodoro
```

## Lancer le projet sur ton Mac

1. Installer XcodeGen puis générer le projet :
   ```sh
   brew install xcodegen
   xcodegen
   open Timeez.xcodeproj
   ```
2. Dans Xcode, pour chacune des cibles `Timeez`, `TimeezMac` et `TimeezWatch` :
   *Signing & Capabilities* → choisir ton **Team**.
   (Ou renseigner `DEVELOPMENT_TEAM` dans `project.yml` une fois pour toutes, puis relancer `xcodegen`.)
3. Vérifier que la capacité **iCloud → CloudKit** coche le conteneur
   `iCloud.com.uncoloredkng.timeez` (Xcode le crée automatiquement sur ton compte au premier build signé).
4. Lancer sur l'iPhone, le Mac et la montre, **connectés au même compte iCloud**.

> Si tu changes l'identifiant `com.uncoloredkng.timeez`, mets aussi à jour le conteneur dans
> `App/Shared/AppEnvironment.swift` et dans les trois fichiers `App/Config/*.entitlements`.

## Ce qui demande ton compte Apple

- **Compte Apple Developer** (payant) : nécessaire pour CloudKit et les notifications push.
  Sans lui, l'app fonctionne en local mais ne se synchronise pas.
- **Conteneur CloudKit** : créé automatiquement par Xcode lors du premier build signé.
  Avant une mise en production, il faudra déployer le schéma (*CloudKit Console → Deploy Schema Changes*).
- **Build et installation** sur tes appareils : depuis Xcode sur ton Mac.

## Tests

```sh
cd Packages/TimeezKit && swift test
```

La CI GitHub (`.github/workflows/ci.yml`) lance les tests et compile les trois apps à chaque push.
