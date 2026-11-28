# Timeez — périmètre de la première version de test (v0.2)

Source : cahier des charges produit (Claude Doc « Timeez : cahier des charges produit »).
Objectif : une app utilisable au quotidien par Fabio sur iPhone (puis Mac et Watch), sans compte
Apple payant. Synchro iCloud hors périmètre (prévue, code CloudKit déjà en place).

Livraison en 3 étapes ; chaque étape donne une app utilisable, testée, installée sur l'iPhone.

## Étape A — Focus complet (Pomodoro, Flowmodoro, templates, historique)

Navigation iPhone/iPad/Mac : onglets **Accueil** (templates + routines), **Timer** (exécution en cours),
**Bilan** (étape C), **Réglages**. Watch : liste des templates favoris → écran du timer.

Pomodoro (plages / défauts) :
- focus 1–180 min (25) ; pause courte 1–60 (5) ; pause longue 1–90 ou désactivée (15) ;
  sessions avant pause longue 2–10 (4) ; nombre total de sessions 1–20 ou illimité (illimité) ;
- enchaînement auto réglable séparément : focus→pause (oui), pause→focus (non) ;
- **Prolonger** +1 / +5 / +10 min sans casser le cycle ; Arrêter la session.

Flowmodoro : pause = clamp(focus / ratio, min, max) puis arrondi.
- ratio 2–10 (5) ; pause min 0–15 min (2) ; pause max 5–60 ou sans limite (30) ;
  arrondi aucun / minute / 5 min (minute) ;
- rappel de focus long 45–180 min ou désactivé (90) : notification douce, jamais d'arrêt forcé.

Session : **intention** facultative (« Rédiger le chapitre 2 ») et **étiquette** (Travail, Études,
Perso, Sport), héritée du template, modifiable après coup.

Templates (élément central, écran d'accueil) :
- nom, icône (SF Symbol), couleur, étiquette, mode + tous ses réglages ;
- créer, modifier, dupliquer, supprimer, favoris, réordonner ;
- fournis au premier lancement : « Deep work » (Flowmodoro ratio 5), « Révisions » (Pomodoro 25/5, 4 sessions),
  « Mails » (Pomodoro 15/3, 2 sessions), « Routine du matin » (étape B) ;
- **lancement rapide** sans template, avec « Enregistrer comme template » à la fin.

Historique : chaque **session** garde une copie figée des réglages (modifier un template ne réécrit pas
l'historique) et ses **segments** (type focus / pause / étape, début, fin, durée réelle, sautée ou non).

## Étape B — Routines (référence d'expérience : Routinery)

- Étapes : tâche minutée (fin auto ou au tap), tâche à cocher sans durée, bloc de focus
  (embarque un template Pomodoro/Flowmodoro), pause/respiration (fin auto). Nom, icône, durée, note.
- Éditeur de routine : ajouter, réordonner (glisser), dupliquer, supprimer des étapes.
- Planification : jours de la semaine + heure de début **ou** heure de fin visée ; rappel par
  notification locale avec action « Démarrer ».
- Exécution : étape en cours, temps restant, étape suivante, heure de fin estimée ;
  Terminer / Passer / Reporter en fin de routine / +1 min ; avance ou retard cumulé (« 3 min d'avance »).
- Résumé de fin : durée réelle vs prévue, étapes faites / passées.
- Suivi : série de jours, taux de complétion 30 jours, écart moyen par étape.

## Étape C — Équilibre

- Bilan jour / semaine / mois : temps de focus, de pause, ratio, par étiquette et par plage horaire
  (Swift Charts).
- Objectif quotidien de focus (4 h) et plafond (6 h) : félicitation à l'objectif, suggestion douce d'arrêter au plafond.
- Pauses sautées comptées ; alerte douce après 2 h sans vraie pause.
- Ton bienveillant : jamais de culpabilisation.

## Hors périmètre de la version de test

Synchro iCloud (compte payant requis), Live Activity / Dynamic Island, widgets et complications,
Siri / Raccourcis, modes Concentration, barre des menus Mac, Rappels, Calendrier, Santé,
blocage d'apps, export CSV, pauses actives guidées, ressenti, journée type, bilan hebdo notifié.

## Choix techniques

- Persistance locale **SwiftData** (iOS 17 / macOS 14 / watchOS 10) pour Template, Routine, Étape,
  Planification, Session, Segment. Modèles compatibles CloudKit (propriétés optionnelles ou avec
  valeur par défaut, pas de contrainte d'unicité, relations optionnelles) pour activer la synchro plus tard.
- Le moteur reste unique : `TimerSnapshot` décrit l'exécution en cours (mode, phase/étape, horodatages),
  `SessionStrategy` décide de l'enchaînement (Pomodoro, Flowmodoro, Routine).
- Logique testée dans TimeezKit (tests unitaires) ; UI SwiftUI partagée.
