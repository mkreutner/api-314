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

Aucun code pour l'instant : le projet en est à la conception.

L'avancement se suit sur le [tableau Kanban du projet](https://github.com/users/mkreutner/projects/7).

Les étapes et les décisions techniques sont dans [`docs/feuille-de-route.md`](docs/feuille-de-route.md).

## Conformité à la norme

API-314 vise une conformité par étapes à l'IEC 61131-3.

Chaque version publiera un tableau de conformité : la liste précise de ce que l'automate réalise, et de ce qu'il ne réalise pas encore.

Aucune conformité n'est revendiquée à ce jour.

## Premier cas d'application

Un carrefour à feux tricolores, spécifié en détail dans un dépôt à part : [`api-314-carrefour`](https://github.com/mkreutner/api-314-carrefour).

Il servira de programme d'essai à l'automate.

## Participer

Les règles de travail (branches, versions, intégration continue) sont dans [`CONTRIBUTING.md`](CONTRIBUTING.md).

## Licence

MIT. Voir [`LICENSE`](LICENSE).
