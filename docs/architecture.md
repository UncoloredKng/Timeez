# Architecture de Timeez

## 1. Le timer est un état, pas un compte à rebours

On ne stocke jamais « il reste 14:32 ». On stocke :

| Champ | Rôle |
|---|---|
| `phase` | focus, petite pause, grande pause |
| `plannedDuration` | durée prévue (`nil` = compte vers le haut, pour le Flowmodoro) |
| `startedAt` | instant du dernier lancement (`nil` = en pause / pas lancé) |
| `accumulated` | temps écoulé avant ce lancement (cumul des segments) |
| `updatedAt`, `updatedBy` | dernière modification, pour résoudre les conflits |

Temps écoulé = `accumulated + (maintenant - startedAt)`.
Chaque appareil calcule l'affichage avec sa propre horloge (synchronisée par le réseau
chez Apple, à quelques millisecondes près). Résultat :

- les écrans affichent la même seconde partout ;
- une action (démarrer, pause…) = **une seule** écriture CloudKit, pas une par seconde ;
- la fin d'une phase n'a besoin d'aucune écriture : tous les appareils la constatent en même temps ;
- en mode « enchaîner automatiquement », chaque appareil calcule la phase suivante avec l'heure
  de fin exacte, donc ils arrivent tous au même état.

## 2. Moteur pur

`TimerEngine.reduce(état, action, stratégie, maintenant, appareil) -> nouvel état`
ne dépend de rien (ni UI, ni réseau). Il est couvert par des tests unitaires.

## 3. Synchronisation

- **CloudKit, base privée** de l'utilisateur, zone `Timeez`, un enregistrement `TimerState/current-timer`.
- L'état est stocké en **JSON** dans le champ `payload` : on fait évoluer le modèle sans migration de schéma.
- **`CKSyncEngine`** (iOS 17 / macOS 14 / watchOS 10) gère l'abonnement, les push silencieux,
  les reprises après coupure réseau et les jetons de changement.
- Envoi immédiat après chaque action ; les autres appareils reçoivent un push silencieux
  et récupèrent le nouvel état (en pratique 1 à 5 secondes).
- Conflits : **le plus récent gagne** (`updatedAt`), égalité départagée par l'identifiant d'appareil.
- Réglages : `NSUbiquitousKeyValueStore` (iCloud clé-valeur), suffisant pour quelques valeurs.

Pistes pour plus tard : WatchConnectivity entre iPhone et montre pour une latence quasi nulle,
Live Activity / Dynamic Island, widgets, complication de montre.

## 4. Pomodoro et Flowmodoro : les stratégies

Tout passe par le protocole `SessionStrategy` :

```swift
protocol SessionStrategy {
    var mode: TimerMode { get }
    func initialFocusDuration() -> TimeInterval?
    func next(after: TimerSnapshot, focusElapsed: TimeInterval) -> (phase, duration, completedFocusCount)
}
```

- `PomodoroStrategy` : durées fixes, grande pause tous les N focus.
- `FlowmodoroStrategy` (réglages `FlowmodoroSettings`) :
  - le focus n'a pas de durée (`nil`) → le timer compte vers le haut ;
  - le bouton « Pause » pendant le focus fait `advance(autoStart: true)` : la pause démarre aussitôt ;
  - pause = `focusElapsed / breakRatio` (ratio 5 par défaut, réglable de 2 à 10), bornée entre
    1 et 30 min ; le temps où le focus était figé ne compte pas ;
  - après la pause, nouveau focus ouvert (toujours en petite pause, pas de grande pause).

Le mode choisi vit dans `Preferences.mode`, à côté de `pomodoro` et `flowmodoro`. Le décodage
des préférences est tolérant : les préférences enregistrées avant le Flowmodoro restent lisibles.

`TimerStore.strategy` suit le mode **du snapshot en cours**, pas celui des réglages. Un changement
de mode s'applique tout de suite si la phase n'a pas commencé, sinon au début du prochain focus :
on n'interrompt jamais une phase en cours. `TimerStore.earnedBreak(at:)` donne la pause gagnée,
affichée sous le chrono.

## 5. Sessions, templates et routines

- **`SessionConfig`** : tout ce qu'il faut pour lancer une session (mode, réglages Pomodoro /
  Flowmodoro, routine, titre, intention, étiquette, template d'origine). Il est copié dans le
  `TimerSnapshot` : la session en cours ne dépend plus des réglages globaux, et l'historique en
  garde une copie figée (modifier un template ne réécrit pas le passé).
- **Templates** (`TemplateRecord`) et **routines** (`RoutineRecord`) sont des modèles SwiftData ;
  les réglages et les étapes y sont stockés en JSON, pour évoluer sans migration.
- **Routines** : `RoutinePlan.expand` déplie les étapes en `RoutineItem` exécutables (un bloc
  Pomodoro donne focus, pause, focus…). Le snapshot garde la liste (`routineItems`, `itemIndex`) :
  « Reporter » déplace l'élément à la fin, `scheduleDelta` cumule l'avance ou le retard.
  `RoutineStrategy` enchaîne les éléments ; la pause d'un bloc Flowmodoro est calculée à la volée.
- **Planification** : `RoutineSchedule` (jours, heure de début ou de fin visée) ; `RoutineReminders`
  programme des notifications locales répétées avec l'action « Démarrer ».

## 6. Historique et bilan

- `HistoryLog.events` (fonction pure) déduit d'une transition d'état les événements à enregistrer :
  début de session, segment terminé (durée réelle, sautée ou non), fin de session (complète ou
  arrêtée). `HistoryStore` les écrit dans SwiftData (`SessionRecord`, `SegmentRecord`).
- `StatsEngine.summarize` agrège les segments sur un jour, une semaine ou un mois (répartition au
  prorata entre heures et jours) ; `DailyGoalStatus` évalue l'objectif et le plafond ;
  `BreakTracker` suit le temps passé sans vraie pause ; `RoutineAnalytics` calcule série,
  complétion sur 30 jours et écart moyen par étape. Tout est testé dans `TimeezKitTests`.
