# Règles de travail

## 1. Suivi des tâches

Le travail se suit sur le [tableau Kanban du projet](https://github.com/users/mkreutner/projects/7).

| Élément | Rôle |
|---|---|
| Issue | Une tâche |
| Jalon | Une étape de la [feuille de route](docs/feuille-de-route.md) |
| Label | Le type de la tâche : `feature`, `fix`, `docs`, `ci` |

Colonnes du tableau :

| Colonne | Sens | Qui y place la carte |
|---|---|---|
| À faire | La tâche est décrite, personne n'y travaille | GitHub, à la création de l'issue |
| En cours | Une branche existe | À la main |
| En revue | Une PR est ouverte | À la main |
| Fait | La PR est fusionnée, l'issue est fermée | GitHub, à la fermeture de l'issue |

Une tâche = une issue = une branche = une PR.

## 2. Branches

| Branche | Rôle | Qui y écrit |
|---|---|---|
| `main` | Les versions publiées, et rien d'autre | Fusion depuis `develop`, par PR |
| `develop` | L'intégration : tout le travail y arrive | Fusion des branches de travail, par PR |
| `feature/xxxx` | Un ajout | Part de `develop`, y revient |
| `fix/xxxx` | Une correction | Part de `develop`, y revient |

Aucun commit direct sur `main` ni sur `develop` : les deux branches sont protégées.

`develop` est la branche par défaut du dépôt. C'est elle qu'un visiteur voit en premier, et c'est elle que vise une nouvelle PR.

## 3. Commits

Messages courts, en français, avec un préfixe de type :

| Préfixe | Usage |
|---|---|
| `feat:` | Un ajout |
| `fix:` | Une correction |
| `docs:` | De la documentation |
| `ci:` | L'intégration continue |
| `chore:` | Le reste : outillage, rangement |

Exemple :

```
feat: lit les entrées dans l'image mémoire
```

## 4. Pull requests

- Une PR vise `develop`, sauf pour publier une version.
- Sa description cite l'issue qu'elle ferme, sous la forme `Closes #12`. À la fusion, GitHub ferme l'issue et la carte passe dans "Fait".
- Ce mot-clé n'agit que pour une PR qui vise la branche par défaut, donc `develop`.
- Une PR ne se fusionne que si l'intégration continue est au vert.
- Une PR met à jour la documentation qu'elle rend fausse : le `README.md`, `docs/architecture.md`, la feuille de route. Une documentation en retard est un défaut, au même titre qu'un test qui échoue.

## 5. Versions

Les versions suivent la forme `vX.Y.Z`.

| Élément | Règle |
|---|---|
| `v0.Y.0` | Une étape de la feuille de route terminée |
| `v0.Y.Z` | Une correction sur une version publiée |
| `v1.0.0` | Le carrefour à feux tourne sur le Raspberry Pi |

Publier une version :

1. Une PR de `develop` vers `main`.
2. Un tag sur `main`.
3. Le tableau de conformité de la version, mis à jour dans la documentation.

## 6. Intégration et livraison continues

| Moment | Ce qui se passe |
|---|---|
| À chaque PR | Compilation et tests |
| À chaque tag | Fabrication des exécutables pour PC et pour Raspberry Pi, attachés à la version publiée |

L'installation sur un automate reste un geste manuel : un automate ne se met pas à jour tout seul.

## 7. Code

- Commentaires en français, identifiants en anglais.
- Aucune constante en dur : les réglages vont dans un fichier de configuration.
- Tout ce qui est validé en simulation doit être le code qui tourne sur le matériel.
- Tout ajout au moteur vient avec ses tests.
- Les normes Fortran 2018 et C11 sont imposées, et tout avertissement est une erreur.
