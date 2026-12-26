# Feuille de route

## 1. Objet

Ce document décrit les étapes prévues pour API-314, et les décisions techniques déjà prises avec leurs raisons.

Il ne suit pas l'avancement au jour le jour : c'est le rôle du tableau Kanban du projet. Chaque étape correspond à un jalon de ce tableau.

## 2. Les étapes

| Étape | Contenu | Ce qui tourne à la fin | Version |
|---|---|---|---|
| 1 | Socle : variables nommées, adresses `%I` `%Q` `%M`, type booléen, cycle de scrutation, simulation | Un automate qui lit et écrit, sans programme | v0.1.0 |
| 2 | Expressions booléennes en texte structuré | Des équations : `sortie := a AND NOT b` | v0.2.0 |
| 3 | SFC : étapes, transitions, actions | Un grafcet simple | v0.3.0 |
| 4 | Blocs standard : temporisateurs, fronts, bascules | Le carrefour à feux, en entier, en simulation | v0.4.0 |
| 5 | Types entiers et durées, texte structuré complet | Du calcul, des boucles, des conditions | v0.5.0 |
| 6 | API REST et page de supervision | L'automate piloté par le réseau | v0.6.0 |
| 7 | Éditeur web : SFC, puis langage à contacts, puis blocs fonctionnels | Un programme dessiné dans le navigateur | v0.7.0 |
| 8 | Communication : Modbus TCP et la suite | L'ouverture vers d'autres équipements | v0.8.0 |

La version v1.0.0 sera publiée quand le carrefour tournera sur le Raspberry Pi.

Point à placer : la couche matérielle du Raspberry Pi n'a pas encore d'étape propre dans cette liste.

## 3. Décisions prises

| Décision | Choix | Raison |
|---|---|---|
| Fabriquer ou utiliser | Le moteur de l'automate est écrit dans le projet | Comprendre comment un API fonctionne à l'intérieur |
| Norme | IEC 61131-3, par étapes | La référence du métier. La norme admet une conformité partielle, déclarée par des tableaux |
| Compilation | Aucune : le programme est interprété | Charger un programme et le voir tourner, comme sur un automate du commerce |
| Langage du moteur | Fortran, avec une fine couche C pour le matériel | Le Fortran porte la logique. Le C est nécessaire pour les broches, l'attente fine et le chien de garde |
| Ordre de construction | Simulation d'abord, matériel ensuite | Rien à acheter pour commencer. Les cas de défaut sont faciles à provoquer |
| Période de scrutation | 10 ms par défaut, réglable | L'ordre de grandeur d'un automate industriel |
| Outil de compilation du moteur | `just` | Simple, déjà en place sur le poste de travail |
| Réglages | Fichier namelist, aucune constante en dur | Changer un réglage sans toucher au code |
| Matériel | Raspberry Pi 4 | Suffisant, broches simples d'accès, consommation modérée |

## 4. Architecture retenue

Trois couches. Une couche ne parle qu'à celle du dessous.

```
+--------------------------------------------------+
|  3. Programme de l'utilisateur                   |
|     un fichier, chargé et interprété             |
+--------------------------------------------------+
|  2. Moteur de l'automate              (Fortran)  |
|     cycle de scrutation, interpréteur,           |
|     temporisations, chien de garde               |
+--------------------------------------------------+
|  1. Interface matériel            (frontière C)  |
|     lire les entrées, écrire les sorties,        |
|     lire l'horloge, attendre                     |
+------------------------+-------------------------+
|  1a. Simulation        |  1b. Raspberry Pi       |
+------------------------+-------------------------+
```

Le cycle de scrutation :

| Ordre | Étape |
|---|---|
| 1 | Lire toutes les entrées d'un coup, dans une image mémoire |
| 2 | Exécuter le programme sur cette image |
| 3 | Écrire toutes les sorties d'un coup |
| 4 | Nourrir le chien de garde, attendre la fin de la période |

Le moteur est identique en simulation et sur le Raspberry Pi : seule la couche 1 change.

## 5. Ce qui reste à décider

| N° | Point |
|---|---|
| 1 | Le format du fichier de programme |
| 2 | Le périmètre exact de chaque étape, sous forme de tableau de conformité |
| 3 | La cohabitation du serveur web et du cycle de 10 ms |
| 4 | Le cadre du front web |
| 5 | La place de la couche matérielle du Raspberry Pi dans les étapes |

## 6. Ce qui reste à vérifier

| N° | Point |
|---|---|
| 1 | Le contenu de l'édition en vigueur de l'IEC 61131-3, dont la liste de ses langages. Le texte de la norme est payant |
| 2 | La version de `libgpiod` fournie par Raspberry Pi OS |
| 3 | La façon dont `gfortran` lit une horloge monotone |
| 4 | La régularité réelle d'un cycle de 10 ms sur le Raspberry Pi 4 |
