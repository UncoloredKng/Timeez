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

## 5. Templates et routines (prévus, non implémentés)

La vision complète de Timeez compte trois piliers : Pomodoro, Flowmodoro, et routines
(type matin / soir, avec une suite de tâches chronométrées). S'y ajoutent des templates
réutilisables. Le squelette reste compatible :

- **Templates** : un template = un `TimerMode` + ses réglages (ex. `PomodoroSettings`,
  `FlowmodoroSettings`) + un nom et une icône. Ils seront stockés en CloudKit comme
  enregistrements séparés (`Template`), et une session démarrée depuis un template copie ses
  réglages dans la stratégie active.
- **Routines** : une routine = une liste ordonnée d'étapes (titre, durée prévue ou libre).
  Elle se pilote avec le même `TimerSnapshot` : chaque étape est une « phase » dont
  `plannedDuration` vient de la routine. Il faudra ajouter au modèle un identifiant de routine
  et l'index de l'étape courante (le payload JSON évolue sans migration CloudKit), et une
  `RoutineStrategy` qui renvoie l'étape suivante.
- **Historique** : chaque phase terminée pourra être enregistrée (`Session` en CloudKit) pour
  les statistiques travail / repos par jour, semaine et mois.

La synchronisation, le moteur et l'interface du timer restent les mêmes pour les trois modes.
