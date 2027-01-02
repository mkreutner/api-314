# Architecture

## 1. Objet

Ce document décrit comment le code d'API-314 est organisé : ses couches, ses modules, et le déroulé d'un tour de scrutation.

Il décrit ce qui existe. Ce qui est prévu est dans la [feuille de route](feuille-de-route.md).

## 2. Les couches

```
+--------------------------------------------------+
|  3. Programme de l'utilisateur                   |
|     pas encore chargé : un point d'accroche      |
+--------------------------------------------------+
|  2. Moteur de l'automate              (Fortran)  |
|     cycle de scrutation, image mémoire, horloge  |
+--------------------------------------------------+
|  1. Interface matériel            (frontière C)  |
|     dix opérations, toujours les mêmes           |
+----------------+----------------+----------------+
|  null          |  sim           |  Raspberry Pi  |
|  réalisation   |  terminal et   |  à venir       |
|  vide          |  clavier       |                |
+----------------+----------------+----------------+
```

Règles :

- Une couche ne parle qu'à la couche juste en dessous.
- Le moteur ne connaît pas la réalisation de l'interface matériel. Elle est choisie à la compilation.
- Le moteur est le même en simulation et sur le matériel. Ce qui est validé en simulation est le code qui tournera sur le Raspberry Pi.

## 3. L'interface matériel

Elle est déclarée dans `src/hal/hal.h` pour le C et dans `src/hal/hal.f90` pour le Fortran. Chaque réalisation fournit ces dix opérations, et rien d'autre.

| Opération | Rôle |
|---|---|
| `hal_init` | Prépare les entrées et les sorties. Toutes les sorties à zéro |
| `hal_read_inputs` | Lit toutes les entrées d'un coup |
| `hal_write_outputs` | Écrit toutes les sorties d'un coup |
| `hal_clock_ns` | Rend le temps d'une horloge qui ne recule jamais, en nanosecondes |
| `hal_sleep_until_ns` | Attend jusqu'à un instant donné |
| `hal_watchdog_kick` | Signale que l'automate est vivant |
| `hal_stop_requested` | Dit si un arrêt a été demandé de l'extérieur |
| `hal_shutdown` | Met les sorties à zéro et libère le matériel |
| `hal_retain_save` | Enregistre les bits rémanents, avec la signature du programme |
| `hal_retain_load` | Relit les bits rémanents, et contrôle la signature du programme |

Choix de conception :

| Choix | Raison |
|---|---|
| Lire et écrire toutes les voies d'un coup | C'est ce qui permet l'image mémoire |
| Attendre jusqu'à un instant, pas pendant une durée | Avec une durée, les petits retards s'additionnent tour après tour |
| Un code de retour par opération | Le moteur décide quoi faire d'une erreur. La couche matériel ne décide de rien |
| La demande d'arrêt passe par l'interface | Ctrl-C ne doit pas tuer l'automate en plein tour, sorties dans l'état où elles se trouvent |
| La mémoire rémanente passe par l'interface | Sur un automate, c'est une mémoire matérielle. Le moteur ne sait pas si elle est un fichier ou une puce |

Les codes de retour sont écrits deux fois, dans `hal.h` et dans `hal.f90`. C'est le prix d'une frontière entre deux langages : toute modification doit être faite aux deux endroits.

### Les réalisations

| Réalisation | Dossier | Entrées | Sorties | Usage |
|---|---|---|---|---|
| `null` | `src/hal/null` | À zéro | Mémorisées | Les tests et l'intégration continue |
| `sim` | `src/hal/sim` | Clavier | Panneau dans le terminal | La mise au point sur PC |
| Raspberry Pi | À venir | Broches | Broches | L'automate réel |

Pour choisir : `just hal=sim build`. Par défaut, c'est `null`.

La mémoire rémanente diffère aussi d'une réalisation à l'autre :

| Réalisation | Mémoire rémanente |
|---|---|
| `null` | Gardée en mémoire vive. Elle est perdue à la fin du programme : elle ne sert qu'aux tests |
| `sim` | Un fichier texte, celui du réglage `file` |

### Le temps accéléré

En simulation, le temps peut être accéléré de x1 à x1000. C'est la réalisation `sim` qui rend un temps accéléré : le moteur n'en sait rien, il voit une horloge qui avance plus vite.

Sur le matériel, accélérer est impossible par construction.

En accéléré, le compteur de dépassements de période n'a plus de sens : une période simulée de 10 ms ne dure que 100 microsecondes réelles à x100.

## 4. Les modules du moteur

| Fichier | Module | Rôle |
|---|---|---|
| `src/engine/config.f90` | `api314_config` | Lit et contrôle le fichier de réglages. Chaque erreur rend un code et un message en anglais |
| `src/engine/address.f90` | `api314_address` | L'analyse des adresses, comme `%IX0.7` |
| `src/engine/clock.f90` | `api314_clock` | L'horloge de l'automate |
| `src/engine/io_image.f90` | `api314_io_image` | L'image mémoire des entrées, des sorties, des bits de mémoire interne et de la zone locale |
| `src/engine/variables.f90` | `api314_variables` | La table des variables : elle donne un nom aux bits |
| `src/engine/engine.f90` | `api314_engine` | Le cycle de scrutation |
| `src/engine/demo.f90` | `api314_demo` | Le programme de démonstration. Provisoire |
| `src/main.f90` | - | Le programme principal |

### Les adresses

Une adresse désigne une voie de l'automate : `%IX1.3` est l'entrée n° 12.

| Morceau | Sens |
|---|---|
| `%` | Annonce une adresse |
| `I`, `Q` ou `M` | La zone : entrées, sorties, ou bits de mémoire interne |
| `X` | La taille : un bit |
| `1` | Le numéro de l'octet, à partir de 0 |
| `.3` | Le numéro du bit dans l'octet, de 0 à 7 |

Le module offre trois opérations.

| Opération | Rôle |
|---|---|
| `parse_address` | Lit le texte d'une adresse et rend la zone, l'octet et le bit |
| `address_to_channel` | Rend le numéro de voie, à partir de 1, et vérifie que la voie existe dans l'automate |
| `channel_to_address` | Rend le texte de l'adresse d'une voie |

Les règles :

- Seules les adresses de bit sont acceptées. Les tailles `B`, `W`, `D` et `L` sont reconnues et refusées : elles arriveront avec les types entiers.
- Le `X` est obligatoire : `%I0.7` est refusée. C'est une restriction voulue, inscrite au [tableau de conformité](conformite.md).
- La casse est ignorée : `%ix0.7` vaut `%IX0.7`.
- Les espaces avant et après l'adresse sont ignorés. Un espace au milieu est une erreur.
- Chaque erreur rend un code et un message en anglais.

La table des variables s'en sert pour placer chaque variable déclarée avec une adresse.

### L'horloge

- Le temps part de zéro au démarrage. Il ne dépend pas de l'heure du jour.
- Il est figé une fois par tour : pendant un tour, toutes les lectures rendent la même valeur.
- Si le matériel rendait un temps en recul, l'horloge garderait sa valeur et compterait l'anomalie.

### L'image mémoire

- Les entrées sont copiées du matériel vers l'image en début de tour.
- Les sorties sont copiées de l'image vers le matériel en fin de tour.
- Entre les deux, le programme ne travaille que sur l'image.
- Aucune opération ne permet d'écrire une entrée : le programme ne peut pas falsifier ce que le matériel a lu.
- Un numéro de voie hors des bornes est refusé avec un code d'erreur.

Les voies sont numérotées à partir de 1.

### Les bits sans borne : la zone `%M` et la zone locale

Deux zones de bits ne sont reliées à aucune borne.

| Zone | Réglage | Rôle |
|---|---|---|
| `%M`, la mémoire interne | `n_memory_bits` | Des bits que le programme adresse : `%MX0.5` |
| La zone locale | `n_local_bits` | Invisible. La table des variables y range les variables déclarées sans adresse |

Chaque bit de ces deux zones a une valeur initiale, faux par défaut. Il est ordinaire ou rémanent ; par défaut, il est ordinaire.

| Événement | Bit ordinaire | Bit rémanent |
|---|---|---|
| Arrêt, puis remise en marche | Conservé | Conservé |
| Réinitialisation à chaud (`reset_warm`) | Remis à sa valeur initiale | Conservé |
| Réinitialisation à froid (`reset_cold`) | Remis à sa valeur initiale | Remis à sa valeur initiale |
| Arrêt du programme, ou coupure de courant | Remis à sa valeur initiale | Conservé |

Ce tableau suit le comportement des variables `RETAIN` décrit dans les documentations de Schneider et de CODESYS. Le texte de la norme n'a pas été lu.

### La mémoire rémanente

Les bits rémanents sont enregistrés par le matériel, puis relus au lancement par `restore_retain`.

| Règle | Détail |
|---|---|
| Quand enregistrer | Quand un bit rémanent a changé, au plus une fois par délai `save_period_ms`, et toujours à l'arrêt propre et après une réinitialisation à froid |
| Sans bit rémanent | Rien n'est jamais enregistré |
| Comment la simulation enregistre | Dans le fichier du réglage `file` : un fichier temporaire est écrit, forcé sur le disque, puis renommé. Une coupure pendant l'écriture laisse l'ancien fichier intact |
| Contrôle à la relecture | Un en-tête, le nombre de bits, la signature du programme et une somme de contrôle. Un fichier abîmé, prévu pour un autre nombre de bits, ou écrit pour un autre programme, est refusé |
| Signature du programme | Un nombre calculé par la table des variables. Il change dès qu'une variable change de nom, de place, de valeur initiale ou de rémanence, ou que la taille d'une zone change |
| Fichier absent | Démarrage à froid, sans erreur |
| Fichier refusé | Démarrage à froid, avec un code et un message. L'enregistrement est refait au premier tour |
| Enregistrement refusé par le matériel | L'automate continue. L'échec est compté, et annoncé à l'arrêt |

Le fichier est un texte de cinq lignes, lisible avec `cat` : l'en-tête, le nombre de bits, la signature du programme, les bits, et la somme de contrôle.

```
API314-RETAIN 2
8
3735928559
01000000
667F86B7
```

Quand le programme change, le fichier de l'ancien programme est donc refusé : l'automate démarre à froid, puis refait l'enregistrement au premier tour. C'est le comportement d'un automate industriel, qui réinitialise ses variables quand on lui charge un nouveau programme.

Deux limites :

- **Une fenêtre de perte.** Entre deux enregistrements, une coupure fait perdre les changements des bits rémanents : jusqu'à une seconde avec le réglage par défaut. Un automate industriel n'a pas cette fenêtre, parce qu'il dispose d'une mémoire secourue.
- **Un tour plus long.** Le tour qui enregistre force une écriture sur le disque. Sur une carte SD, elle peut dépasser la période. Le dépassement est alors compté. La durée réelle n'a pas encore été mesurée sur le Raspberry Pi.

### La table des variables

Elle donne un nom aux bits : le programme écrit `bp_acquittement`, et ne parle plus d'adresse.

| Ce qu'on déclare | Détail |
|---|---|
| Un nom | Des lettres sans accent, des chiffres et des tirets bas, sans commencer par un chiffre, 64 caractères au plus. La casse est ignorée : `Feu1_Rouge` et `feu1_rouge` sont la même variable |
| Un type | `BOOL`, le seul pour l'instant |
| Une adresse, facultative | `%IX0.0`, `%QX1.3` ou `%MX0.5`. Sans adresse, la variable reçoit un bit de la zone locale |
| Une valeur initiale, facultative | Faux par défaut |
| La rémanence, facultative | Non rémanente par défaut |

Les règles :

| Règle | Détail |
|---|---|
| Un nom ne sert qu'une fois | Un nom déjà pris est refusé |
| Une adresse ne sert qu'une fois | Deux variables sur la même adresse sont refusées |
| Une entrée ne s'écrit pas | Écrire une variable placée sur `%I` est refusé |
| Pas de valeur initiale sur une entrée ou une sortie | Seules les zones `%M` et locale en ont une |
| Pas de rémanence sur une entrée ou une sortie | Seules les zones `%M` et locale peuvent être rémanentes |
| Zone locale pleine | La déclaration est refusée, et le message demande d'augmenter `n_local_bits` |

Trois de ces règles sont des restrictions de cette version, inscrites au [tableau de conformité](conformite.md) : une adresse ne sert qu'une fois, pas de valeur initiale sur une sortie, pas de rémanence sur une sortie.

L'ordre au lancement :

| Ordre | Opération | Effet |
|---|---|---|
| 1 | `engine%init` | L'image est créée, tous les bits à faux |
| 2 | `table%init`, puis `table%add` pour chaque variable | La table est remplie |
| 3 | `engine%load_variables` | Les valeurs initiales et les drapeaux "rémanent" sont posés dans l'image. Les bits sans borne prennent leur valeur initiale |
| 4 | `engine%restore_retain` | Les variables rémanentes retrouvent leur valeur enregistrée |

Aujourd'hui, la table se remplit depuis le code : seuls les tests s'en servent. Le chargement depuis un fichier de programme viendra ensuite.

## 5. Le cycle de scrutation

Un tour enchaîne toujours les mêmes temps.

| Ordre | Action |
|---|---|
| 1 | Figer l'horloge |
| 2 | Lire les entrées dans l'image |
| 3 | Exécuter le programme, si l'automate est en marche |
| 4 | Écrire les sorties de l'image vers le matériel |
| 5 | Nourrir le chien de garde |
| 6 | Enregistrer les bits rémanents, s'ils ont changé et si le délai minimal est écoulé |
| 7 | Mesurer la durée du tour, puis attendre la fin de la période |

### Les deux états

| État | Programme | Sorties | Bits de mémoire |
|---|---|---|---|
| Arrêt | Non exécuté | Toutes forcées à zéro, à chaque tour | Conservés |
| Marche | Exécuté | Celles que le programme décide | Ceux que le programme décide |

Dans les deux états, le cycle tourne et les entrées sont lues.

### Les règles de sûreté

| Situation | Comportement |
|---|---|
| La lecture des entrées échoue | L'automate passe à l'arrêt : sorties à zéro |
| Un tour dure plus que la période | Le dépassement est compté. Le tour suivant part aussitôt, sans rattrapage |
| Un arrêt est demandé | Le tour en cours se termine, les bits rémanents sont enregistrés, les sorties sont mises à zéro, le matériel est libéré |
| L'enregistrement des bits rémanents échoue | L'automate continue. L'échec est compté |

### Le point d'accroche du programme

Le moteur appelle, à chaque tour en marche, une procédure qu'on lui fournit. Elle reçoit l'image et l'horloge.

Aujourd'hui, seuls le programme de démonstration et les tests s'en servent. À l'étape 2, c'est l'interpréteur qui s'y branchera.

## 6. Les tests

- Un test est un simple programme Fortran, sans bibliothèque. Il s'arrête avec un code d'erreur au premier échec.
- `just test` les compile et les lance tous.
- Les tests du moteur utilisent toujours la réalisation `null`, quelle que soit celle choisie pour l'automate.
- Les réalisations `null` et `sim` ont quelques fonctions réservées aux tests : fixer une entrée, relire une sortie, injecter une touche. Elles sont déclarées dans des fichiers à part. Le moteur ne les voit pas.

| Programme de test | Ce qu'il vérifie |
|---|---|
| `test_config` | La lecture des réglages |
| `test_address` | L'analyse des adresses |
| `test_hal` | Les opérations de l'interface, sur la réalisation `null` |
| `test_clock` | L'horloge |
| `test_io_image` | L'image mémoire |
| `test_variables` | La table des variables |
| `test_engine` | Le cycle de scrutation |
| `test_hal_sim` | La simulation, sans terminal |

## 7. Les règles du code

| Règle | Détail |
|---|---|
| Normes | Fortran 2018 et C11, imposées aux compilateurs |
| Avertissements | Tous activés, et traités comme des erreurs |
| Réglages | Dans `config/defaut.nml`. Aucune constante en dur |
| Langue | Commentaires en français, identifiants en anglais |
| Nommage | Modules préfixés `api314_` |
