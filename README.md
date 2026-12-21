# Analyse de la performance commerciale d'Olist

Olist est une marketplace brésilienne qui met en relation des vendeurs indépendants et des clients. À partir de ses données publiques (environ 99 000 commandes, de septembre 2016 à octobre 2018), ce projet répond à une question de direction commerciale : comment continuer à faire croître le chiffre d'affaires, et qu'est-ce qui freine la satisfaction des clients ?

Le projet va des fichiers bruts jusqu'au tableau de bord : import et nettoyage dans PostgreSQL, analyse SQL, modèle en étoile, mesures DAX et dashboard Power BI de 4 pages.

Outils : PostgreSQL, SQL, Power BI, DAX, Git.

![Page Vue d'ensemble du dashboard](powerbi/captures/vue_ensemble.jpg)

## Résultats clés

| Question métier | Réponse |
|---|---|
| Le chiffre d'affaires progresse-t-il ? | Oui, +138 % de janvier à août 2018 par rapport à la même période de 2017 (3,08 à 7,34 M R$). Mais les ventes plafonnent depuis début 2018. |
| Quelles catégories comptent ? | 10 catégories font 62 % du CA. Le linge de maison, première catégorie en commandes, est noté 3,97, sous la moyenne de 4,12. |
| Les clients reviennent-ils ? | Très peu : 3 % des clients ont passé au moins deux commandes. |
| Où la satisfaction baisse-t-elle ? | Dans les États où la date promise n'est pas tenue. Rio de Janeiro, 2e marché, a 12,1 % de commandes en retard et une note de 3,90. |
| Les retards pèsent-ils sur les notes ? | Oui : 62 % de clients mécontents en cas de retard, contre 9 % à l'heure. |
| L'activité dépend-elle de quelques vendeurs ? | Non : les 10 premiers font 13 % du CA. Mais 3 d'entre eux ont une note sous 4. |

Le constat le plus utile : les clients acceptent un délai long s'il est annoncé. L'Amazonas est livré en 26 jours en moyenne, avec 2,8 % de retards, et garde une note de 4,22. Rio est livré en 15 jours, avec 12,1 % de retards, et tombe à 3,90. C'est la promesse non tenue qui va de pair avec les mauvaises notes, pas la durée.

## Recommandations

1. Tenir la promesse de livraison, en commençant par Rio de Janeiro : dates annoncées plus réalistes et alerte au client dès qu'un retard est probable.
2. Travailler la deuxième commande : une relance après une première livraison réussie, avec le taux de réachat suivi comme indicateur.
3. Augmenter le panier moyen, stable autour de 137 R$, par des ventes croisées ou un seuil de livraison gratuite.
4. Suivre la qualité des gros vendeurs et des catégories à fort volume dont la note est sous 4.

Le détail des requêtes, des résultats et des recommandations est dans [analyse.md](analyse.md).

## Dashboard Power BI

Quatre pages, avec des filtres par année et par État. Chaque page a un titre qui donne la conclusion et un encadré « À retenir ».

### Produits
![Page Produits](powerbi/captures/produits.jpg)

### Clients et satisfaction
![Page Clients et satisfaction](powerbi/captures/clients_satisfaction.jpg)

### Vendeurs
![Page Vendeurs](powerbi/captures/vendeurs.jpg)

## Méthode

Les données passent par trois schémas dans PostgreSQL :

```mermaid
flowchart LR
    A[9 fichiers CSV] --> B[staging<br>données brutes]
    B --> C[clean<br>typé et nettoyé]
    C --> D[analytics<br>modèle en étoile]
    C --> E[Analyse SQL]
    D --> F[Power BI]
```

- Contrôle qualité : 27 contrôles sur les doublons, les dates incohérentes, les valeurs manquantes et les liens entre tables.
- Nettoyage : 9 règles documentées en tête de script. Aucune commande n'est supprimée, les annulations sont repérées par un indicateur.
- Analyse : une requête par question métier (CTE, fonctions de fenêtrage, agrégations conditionnelles).
- Modèle : deux tables de faits, `fait_ventes` (un article vendu) et `fait_commandes` (une commande), qui partagent les dimensions date et client. Produit et vendeur se rattachent à `fait_ventes`.
- DAX : comparaison avec l'année précédente, taux de réachat, classements dynamiques, `TREATAS` pour filtrer les notes par catégorie et par vendeur. Les mesures sont expliquées dans [mesures_dax.md](powerbi/mesures_dax.md).

Trois choix qui changent les chiffres :

- Le CA est la somme des prix des articles, hors frais de port et commandes annulées. Les paiements ne conviennent pas : ils incluent des intérêts et des bons d'achat.
- Le réachat se calcule sur `customer_unique_id`. L'autre identifiant, `customer_id`, change à chaque commande et donnerait 0 % de réachat.
- Les notes se calculent par commande et non par article, pour ne pas compter plusieurs fois une même commande.

## Contenu du dépôt

| Chemin | Contenu |
|---|---|
| `analyse.md` | Analyse complète : question, requête, résultats, interprétation |
| `sql/00_import_staging.sql` | Import des CSV |
| `sql/00_inventaire.sql` | Nombre de lignes de chaque table |
| `sql/01_controles_qualite.sql` | Contrôles qualité |
| `sql/02_nettoyage.sql` | Nettoyage et typage |
| `sql/03_analyse.sql` | Requêtes des 6 questions métier |
| `sql/04_modele_etoile.sql` | Modèle en étoile |
| `powerbi/` | Mesures DAX, thème et captures du dashboard |
| `data/` | Où télécharger les données |

## Reproduire le projet

Il faut PostgreSQL (testé avec la version 16, développé avec la 18).

1. Télécharger les données et les placer dans `data/` ([instructions](data/README.md)).
2. Depuis la racine du dépôt, lancer les scripts dans l'ordre :

```bash
createdb -U postgres olist
psql -U postgres -d olist -f sql/00_import_staging.sql
psql -U postgres -d olist -f sql/01_controles_qualite.sql
psql -U postgres -d olist -f sql/02_nettoyage.sql
psql -U postgres -d olist -f sql/03_analyse.sql
psql -U postgres -d olist -f sql/04_modele_etoile.sql
```

3. Dans Power BI Desktop, se connecter à la base `olist` et importer les tables du schéma `analytics`, puis créer les mesures décrites dans `powerbi/mesures_dax.md`.

## Limites

- Les données ne contiennent ni coûts ni marges : l'analyse porte sur le chiffre d'affaires, pas sur la rentabilité.
- Le lien entre retard et mauvaise note est très net, mais c'est une corrélation, pas une preuve de cause à effet.
- Les données s'arrêtent en 2018. Les comparaisons entre années portent sur janvier à août : après août 2018, les mois sont incomplets.

## Source

[Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce), publié sur Kaggle. Données anonymisées par Olist.
