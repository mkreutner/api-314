# API-314

Un automate programmable industriel (API) libre, sur Raspberry Pi.

## En bref

| Point | Choix |
|---|---|
| Matériel | Raspberry Pi 4 |
| Norme visée | IEC 61131-3, par étapes |
| Programmation | Sans compilation : l'automate lit son programme et l'exécute |
| Langage principal | SFC, la forme normalisée du grafcet |
| Moteur | Fortran, avec une fine couche C pour le matériel |
| Mise au point | Simulation sur PC avant le matériel |
| Licence | MIT |

## Pourquoi ce projet

Un automate libre sur Raspberry Pi existe déjà : OpenPLC. API-314 ne cherche pas à le remplacer.

Ce qui le distingue :

- **Pas de compilation.** Le programme est un fichier que le moteur interprète. On le charge, il tourne.
- **Le grafcet au centre.** Le SFC est le premier langage réalisé, pas le dernier.
- **Un moteur lisible.** Assez petit pour être lu en entier et compris.
- **Un éditeur dans le navigateur.** Prévu en fin de route.

## Où en est le projet

Le projet en est à l'étape 1 de sa [feuille de route](docs/feuille-de-route.md) : le socle.

| Ce qui fonctionne | Ce qui manque encore |
|---|---|
| Le cycle de scrutation à période fixe | Le chargement d'un programme |
| L'image mémoire des entrées, des sorties et des bits de mémoire | Le Raspberry Pi : seule la simulation existe |
| La table des variables : un nom pour chaque bit, avec ou sans adresse | |
| L'horloge de l'automate | Tous les langages de programmation |
| L'analyse des adresses, comme `%IX0.7` | |
| Les états "arrêt" et "marche" | |
| Les bits de mémoire rémanents, conservés après une coupure de courant | |
| Une simulation dans le terminal | |

L'automate tourne donc, mais il ne sait pas encore exécuter un programme écrit par un utilisateur.

L'avancement se suit sur le [tableau Kanban du projet](https://github.com/users/mkreutner/projects/7).

## Essayer

Il faut un système Linux avec `gfortran`, `gcc` et [`just`](https://github.com/casey/just). Sous Debian ou Ubuntu :

```bash
sudo apt install gfortran gcc just
```

Compiler et lancer les tests :

```bash
just test
```

Lancer la simulation, avec le programme de démonstration :

```bash
just hal=sim run --demo
```

Un panneau s'affiche dans le terminal :

```
API-314, simulation        temps 00:00:12.340   vitesse x1

Entrées    1  2  3  4  5  6  7  8
           .  #  .  .  .  .  .  .

Sorties    1  2  3  4  5  6  7  8
           .  #  .  .  .  .  .  .
```

`#` désigne une voie à 1, `.` une voie à 0.

| Touche | Effet |
|---|---|
| `1` à `9`, puis `a` à `p` | Bascule une entrée |
| `+` et `-` | Vitesse du temps : x1, x10, x100, x1000 |
| `q` ou Ctrl-C | Arrête l'automate : sorties à zéro, puis bilan |

Le programme de démonstration recopie chaque entrée sur la sortie de même numéro. Il est provisoire : il disparaîtra quand l'automate saura charger un programme.

Les autres commandes :

| Commande | Effet |
|---|---|
| `just` | Liste les commandes |
| `just build` | Compile l'automate |
| `just run` | Lance l'automate sans écran, à l'arrêt, jusqu'à Ctrl-C |
| `just clean` | Supprime les fichiers produits |

Les réglages sont dans `config/defaut.nml` : période de scrutation, nombre d'entrées et de sorties. Les modifier ne demande aucune recompilation.

## Comment c'est fait

L'organisation du code est décrite dans [`docs/architecture.md`](docs/architecture.md).

## Conformité à la norme

API-314 vise une conformité par étapes à l'IEC 61131-3.

Chaque version publie un tableau de conformité : la liste précise de ce que l'automate réalise, de ce qu'il réalise avec une restriction, et de ce qu'il ne réalise pas encore.

Le tableau de la version en préparation est dans [`docs/conformite.md`](docs/conformite.md). Il est écrit d'après les documentations publiques des constructeurs : le texte de la norme, payant, n'a pas encore été consulté.

Aucune conformité n'est revendiquée à ce jour.

## Premier cas d'application

Un carrefour à feux tricolores, spécifié en détail dans un dépôt à part : [`api-314-carrefour`](https://github.com/mkreutner/api-314-carrefour).

Il servira de programme d'essai à l'automate.

## Participer

Les règles de travail (branches, versions, intégration continue) sont dans [`CONTRIBUTING.md`](CONTRIBUTING.md).

## Licence

MIT. Voir [`LICENSE`](LICENSE).
