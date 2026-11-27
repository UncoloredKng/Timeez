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

## 4. Place du Flowmodoro (non implémenté)

Tout passe par le protocole `SessionStrategy` :

```swift
protocol SessionStrategy {
    var mode: TimerMode { get }
    func initialFocusDuration() -> TimeInterval?
    func next(after: TimerSnapshot, focusElapsed: TimeInterval) -> (phase, duration, completedFocusCount)
}
```

Une future `FlowmodoroStrategy` :

- renverra `nil` pour la durée du focus → le timer compte vers le haut (déjà géré par `TimerSnapshot`) ;
- recevra `focusElapsed` (temps réellement concentré) au moment où l'utilisateur décide de faire une pause ;
- calculera la pause, par exemple `focusElapsed / 5`, ou selon des paliers à définir ensemble.

Le modèle, la synchronisation et l'interface n'auront pas à changer, seulement la stratégie
et un sélecteur de mode dans les réglages.
