# Règles de travail

## 1. Suivi des tâches

Le travail se suit sur le tableau Kanban du projet, dans l'onglet "Projects" du dépôt.

| Élément | Rôle |
|---|---|
| Issue | Une tâche |
| Jalon | Une étape de la [feuille de route](docs/feuille-de-route.md) |
| Label | Le type de la tâche : `feature`, `fix`, `docs`, `ci` |

Colonnes du tableau :

| Colonne | Sens |
|---|---|
| À faire | La tâche est décrite, personne n'y travaille |
| En cours | Une branche existe |
| En revue | Une PR est ouverte |
| Fait | La PR est fusionnée |

Une tâche = une issue = une branche = une PR.

## 2. Branches

| Branche | Rôle | Qui y écrit |
|---|---|---|
| `main` | Les versions publiées, et rien d'autre | Fusion depuis `develop`, par PR |
| `develop` | L'intégration : tout le travail y arrive | Fusion des branches de travail, par PR |
| `feature/xxxx` | Un ajout | Part de `develop`, y revient |
| `fix/xxxx` | Une correction | Part de `develop`, y revient |

Aucun commit direct sur `main` ni sur `develop`.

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
- Sa description cite l'issue qu'elle ferme, sous la forme `Closes #12` : la carte du Kanban avance alors toute seule.
- Une PR ne se fusionne que si l'intégration continue est au vert.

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
