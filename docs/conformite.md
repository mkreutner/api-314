# Conformité à l'IEC 61131-3

Ce document dit, point par point, ce qu'API-314 réalise de la norme IEC 61131-3, ce qu'il réalise avec une restriction, et ce qu'il ne réalise pas.

**Version décrite : 0.1.0, en préparation.** Ce tableau est une première version. Il sera complété quand l'automate saura charger un programme depuis un fichier.

## 1. Avertissement

Le texte de la norme est payant : il n'a pas été lu pour écrire ce document.

| Ce que ce document est | Ce qu'il n'est pas |
|---|---|
| Un inventaire honnête de ce que l'automate fait, rangé selon les notions de la norme | Une déclaration de conformité au sens de la norme |
| Écrit d'après les documentations publiques d'ABB, de Schneider, de CODESYS et d'OpenPLC | Vérifié contre le texte de la norme |

Les tableaux ne portent donc aucun numéro de tableau de la norme. Ils les porteront quand le texte aura été consulté.

**Aucune conformité n'est revendiquée à ce jour.**

## 2. Comment lire les tableaux

| État | Sens |
|---|---|
| Oui | Réalisé et testé |
| Restreint | Réalisé, avec une restriction décrite dans la colonne "Détail" |
| Non | Pas encore réalisé |

## 3. Les noms

| Élément | État | Détail |
|---|---|---|
| Lettres, chiffres et tirets bas | Oui | Les lettres accentuées sont refusées |
| Un nom ne commence pas par un chiffre | Oui | |
| La casse est ignorée | Oui | `Feu1_Rouge` et `feu1_rouge` sont la même variable |
| Longueur d'un nom | Restreint | 64 caractères au plus |
| Mots réservés refusés comme noms | Non | `BOOL` ou `VAR` sont acceptés comme noms, faute d'analyseur de programme |

## 4. Les types de données

| Élément | État | Détail |
|---|---|---|
| `BOOL` | Oui | |
| Entiers, réels, durées, dates, chaînes | Non | Prévus à l'étape 5 de la feuille de route |
| Types définis par l'utilisateur, tableaux, structures | Non | |

## 5. Les variables

| Élément | État | Détail |
|---|---|---|
| Variable nommée, sans adresse | Oui | Rangée dans une zone locale, de taille `n_local_bits` |
| Variable placée à une adresse, mot-clé `AT` | Restreint | Adresses de bit seulement. Deux variables ne peuvent pas partager la même adresse |
| Valeur initiale | Restreint | Acceptée pour la zone `%M` et pour les variables sans adresse. Refusée sur une entrée et sur une sortie |
| Variable rémanente, mot-clé `RETAIN` | Restreint | Acceptée pour la zone `%M` et pour les variables sans adresse. Refusée sur une entrée et sur une sortie |
| Variable non rémanente | Oui | C'est le cas par défaut |
| Constante, mot-clé `CONSTANT` | Non | |
| Déclaration dans un fichier de programme (`VAR` ... `END_VAR`) | Non | Les variables se déclarent aujourd'hui depuis le code de l'automate |
| Variables globales, d'entrée, de sortie, temporaires | Non | Une seule table de variables, commune à tout le programme |

## 6. Les adresses directes

| Élément | État | Détail |
|---|---|---|
| Zone `%I`, les entrées | Oui | |
| Zone `%Q`, les sorties | Oui | |
| Zone `%M`, la mémoire interne | Oui | |
| Taille `X`, un bit : `%IX0.7` | Oui | |
| Bit sans préfixe de taille : `%I0.7` | Non | Refusée par choix : le `X` est obligatoire. D'après la documentation d'ABB, cette écriture désigne aussi un bit |
| Tailles `B`, `W`, `D`, `L` : `%IW2` | Non | Reconnues et refusées avec un message. Prévues à l'étape 5 |
| Adresse à plus de deux niveaux : `%IX1.2.3` | Non | |
| Adresse incomplète, avec `*` | Non | |
| Casse ignorée | Oui | `%ix0.7` vaut `%IX0.7` |

## 7. Les langages

| Langage | État | Étape prévue |
|---|---|---|
| Texte structuré (ST) | Non | 2, puis 5 |
| Diagramme fonctionnel en séquence (SFC), le grafcet | Non | 3 |
| Langage à contacts (LD) | Non | 7 |
| Blocs fonctionnels (FBD) | Non | 7 |
| Liste d'instructions (IL) | Non | Non prévu |

Aucun langage n'est réalisé : l'automate ne sait pas encore exécuter un programme écrit par un utilisateur.

## 8. Les fonctions et les blocs fonctionnels standard

| Élément | État | Étape prévue |
|---|---|---|
| Temporisateurs, fronts, bascules, compteurs | Non | 4 |
| Fonctions standard : logiques, arithmétiques, de comparaison | Non | 2 et 5 |

## 9. L'exécution

| Élément | État | Détail |
|---|---|---|
| Cycle de scrutation à période fixe | Oui | Une seule tâche, cyclique |
| Image des entrées et des sorties | Oui | Les entrées sont lues en début de tour, les sorties écrites en fin de tour |
| États "arrêt" et "marche" | Oui | À l'arrêt, les sorties sont forcées à zéro et les variables gardent leur valeur |
| Réinitialisation à chaud | Restreint | L'opération existe dans le moteur. Aucune commande ne permet encore de la demander de l'extérieur |
| Réinitialisation à froid | Restreint | Même remarque |
| Conservation des variables rémanentes après une coupure de courant | Restreint | Par un fichier, enregistré au plus une fois par délai réglable. Une coupure peut faire perdre les derniers changements |
| Réinitialisation quand le programme change | Oui | Le fichier des variables rémanentes d'un autre programme est refusé |
| Plusieurs tâches, priorités, tâches sur événement | Non | |
| Configurations, ressources | Non | |

## 10. Les limites de cette réalisation

| Paramètre | Valeur | Réglage |
|---|---|---|
| Période de scrutation | De 1 à 1000 ms | `period_ms` |
| Nombre d'entrées tout ou rien | De 0 à 1024 | `n_inputs` |
| Nombre de sorties tout ou rien | De 0 à 1024 | `n_outputs` |
| Nombre de bits de la zone `%M` | De 0 à 1024 | `n_memory_bits` |
| Nombre de variables sans adresse | De 0 à 1024 | `n_local_bits` |
| Longueur d'un nom de variable | 64 caractères | Aucun |
| Délai entre deux enregistrements des variables rémanentes | De 10 ms à 1 heure | `save_period_ms` |

## 11. Ce qui reste à vérifier dans le texte de la norme

| N° | Point |
|---|---|
| 1 | Une adresse de bit sans préfixe de taille est-elle bien une écriture de la norme, et pas seulement de certains constructeurs ? |
| 2 | La norme ignore-t-elle la casse dans les noms et dans les adresses ? |
| 3 | Les règles exactes d'écriture d'un nom, en particulier sur les tirets bas |
| 4 | La norme admet-elle une valeur initiale et la rémanence sur une sortie ? |
| 5 | La norme admet-elle deux variables sur la même adresse ? |
| 6 | Les définitions exactes du redémarrage à chaud et du redémarrage à froid |
| 7 | La liste d'instructions (IL) fait-elle encore partie de l'édition en vigueur ? |
