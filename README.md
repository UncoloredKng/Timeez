# Timeez

Minuteur de focus (Pomodoro et Flowmodoro) pour iPhone, iPad, Mac et Apple Watch,
avec synchronisation en temps réel entre tous tes appareils via iCloud.

## Ce qui est en place (v0.2, version de test)

- **Accueil en onglets** (Accueil, Timer, Bilan, Réglages) ; sur la montre, favoris puis timer.
- **Pomodoro** complet : focus 1–180 min, pauses courte et longue (désactivable), sessions avant la
  pause longue, nombre total de sessions ou illimité, enchaînements automatiques réglables.
- **Flowmodoro** : le focus compte vers le haut ; « Pause » lance une pause = focus ÷ ratio, bornée
  et arrondie, avec un rappel doux de focus long.
- **Prolonger** (+1/+5/+10 min), Passer, Arrêter ; **intention** et **étiquette** par session.
- **Templates** (créer, modifier, dupliquer, supprimer, favoris, réordonner) et lancement rapide
  avec « Enregistrer comme template ».
- **Routines** façon Routinery : tâches minutées ou à cocher, blocs de focus, respiration ;
  planification (début ou fin visée) avec rappel « Démarrer » ; exécution pas à pas avec heure de
  fin estimée, avance / retard, report en fin de routine ; résumé et suivi (série, 30 jours, écarts).
- **Bilan** jour / semaine / mois (Swift Charts) : focus, pauses, ratio, étiquettes, plages horaires,
  objectif quotidien et plafond, pauses sautées, alerte douce après 2 h sans vraie pause.
- **Historique** local SwiftData (sessions + segments, réglages figés), modèles compatibles CloudKit.
- Synchronisation iCloud prête mais désactivée (compte Apple Developer payant requis).

## Structure

```
Packages/TimeezKit/          Cœur partagé (Swift Package)
  Sources/TimeezKit/Core/    Modèle, moteur pur, stratégies, routines, statistiques, store
  Sources/TimeezKit/Persistence/  Modèles SwiftData, historique, contenu par défaut
  Sources/TimeezKit/Routines/     Éditeur, rappels et suivi des routines
  Sources/TimeezKit/Sync/    Synchronisation CloudKit (CKSyncEngine)
  Sources/TimeezKit/UI/      Écrans SwiftUI + thème
  Tests/                     Tests unitaires du moteur
App/Shared/                  App iPhone/iPad + Mac
App/Watch/                   App Apple Watch
App/Config/                  Entitlements (iCloud, push)
project.yml                  Définition du projet Xcode (XcodeGen)
docs/architecture.md         Choix techniques, stratégies Pomodoro / Flowmodoro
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
3. Lancer sur l'iPhone, le Mac et la montre.

### Activer la synchronisation entre appareils

Par défaut la synchro iCloud est **désactivée** pour que l'app fonctionne avec un compte
Apple gratuit (« Personal Team »), qui ne donne pas accès à iCloud/CloudKit.
Avec le programme Apple Developer payant :

1. Dans `App/Config/Timeez.xcconfig`, passer `TIMEEZ_CLOUD_SYNC = YES`.
2. Relancer `xcodegen`, re-choisir l'équipe (payante) dans *Signing & Capabilities*.
3. Vérifier que la capacité **iCloud → CloudKit** coche `iCloud.com.uncoloredkng.timeez`.
4. Lancer sur les appareils, **connectés au même compte iCloud**.

> Astuce : crée `App/Config/Local.xcconfig` (non versionné) contenant
> `DEVELOPMENT_TEAM = TONTEAMID` pour ne plus avoir à re-choisir l'équipe après chaque `xcodegen`.

> Si tu changes l'identifiant `com.uncoloredkng.timeez`, mets aussi à jour le conteneur dans
> `App/Shared/AppEnvironment.swift` et dans les fichiers `App/Config/*-Cloud.entitlements`.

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
