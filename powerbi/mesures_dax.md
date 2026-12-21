# Mesures DAX du dashboard Olist

Fichier : `olist_dashboard.pbix`. Toutes les mesures sont rangées dans la table `_Mesures`.

## Le modèle utilisé

Les données viennent du schéma `analytics` de PostgreSQL (script `sql/04_modele_etoile.sql`), importées depuis `localhost`, base `olist`.

| Table | Rôle | Grain |
|---|---|---|
| `fait_ventes` | Fait | 1 article vendu (hors commandes annulées) |
| `fait_commandes` | Fait | 1 commande (toutes les commandes) |
| `dim_date` | Dimension | 1 jour, de 2016 à 2018, marquée comme table de dates |
| `dim_client` | Dimension | 1 client par commande (`customer_id`), avec `customer_unique_id` |
| `dim_produit` | Dimension | 1 produit |
| `dim_vendeur` | Dimension | 1 vendeur |

Relations : toutes de type plusieurs-à-un (*:1), avec un filtrage dans un seul sens, de la dimension vers le fait.

- `fait_ventes` est reliée à `dim_date`, `dim_client`, `dim_produit` et `dim_vendeur`.
- `fait_commandes` est reliée à `dim_date` et `dim_client`.
- Il n'y a pas de lien direct entre les deux tables de faits. Elles communiquent par les dimensions communes (date et client). Un lien direct aurait créé des chemins ambigus entre les tables.
- Les colonnes de clés des tables de faits sont masquées : on filtre toujours par les dimensions.

## Ventes

### CA
```dax
CA = SUM ( fait_ventes[prix] )
```
Format : nombre entier, séparateur de milliers.
Somme des prix des articles. Les commandes annulées sont déjà exclues de `fait_ventes`, et les frais de port ne sont pas comptés.

### Nb commandes
```dax
Nb commandes = DISTINCTCOUNT ( fait_ventes[order_id] )
```
Format : nombre entier, séparateur de milliers.
Nombre de commandes distinctes. On compte les `order_id` distincts car une commande peut contenir plusieurs articles.

### Panier moyen
```dax
Panier moyen = DIVIDE ( [CA], [Nb commandes] )
```
Format : nombre décimal, 2 décimales.
CA moyen par commande. DIVIDE renvoie une valeur vide au lieu d'une erreur si le dénominateur vaut 0.

### CA N-1
```dax
CA N-1 = CALCULATE ( [CA], SAMEPERIODLASTYEAR ( dim_date[date] ) )
```
Format : nombre entier, séparateur de milliers.
CA de la même période un an plus tôt. Cette mesure ne fonctionne que parce que `dim_date` est un calendrier continu marqué comme table de dates.

### Évolution en %
```dax
Évolution en % =
IF (
    ISBLANK ( [CA] ),
    BLANK (),
    DIVIDE ( [CA] - [CA N-1], [CA N-1] )
)
```
Format : pourcentage, 1 décimale.
Croissance par rapport à l'année précédente. Le IF évite d'afficher -100 % sur les mois qui n'ont pas encore de ventes (fin 2018).

## Clients

### Nb clients
```dax
Nb clients =
CALCULATE (
    DISTINCTCOUNT ( dim_client[customer_unique_id] ),
    fait_ventes
)
```
Format : nombre entier, séparateur de milliers.
Nombre de vrais clients ayant acheté sur la période filtrée. Le filtre `fait_ventes` limite le calcul aux clients qui ont une vente, sinon la mesure compterait toute la table clients quelle que soit la date choisie.

### Taux de réachat
```dax
Taux de réachat =
VAR clients =
    CALCULATETABLE (
        VALUES ( dim_client[customer_unique_id] ),
        fait_ventes
    )
VAR clients_avec_nb_cmd =
    ADDCOLUMNS (
        clients,
        "nb_cmd", CALCULATE ( DISTINCTCOUNT ( fait_ventes[order_id] ) )
    )
RETURN
    DIVIDE (
        COUNTROWS ( FILTER ( clients_avec_nb_cmd, [nb_cmd] >= 2 ) ),
        COUNTROWS ( clients_avec_nb_cmd )
    )
```
Format : pourcentage, 1 décimale.
Part des clients qui ont passé au moins 2 commandes sur la période. On construit la liste des clients, on compte les commandes de chacun, puis on divise le nombre de clients à 2 commandes ou plus par le nombre total. Résultat sur toute la période : 3 %, comme en Q3.

## Livraison et satisfaction

### Note moyenne
```dax
Note moyenne =
CALCULATE (
    AVERAGE ( fait_commandes[note] ),
    TREATAS ( VALUES ( fait_ventes[order_id] ), fait_commandes[order_id] )
)
```
Format : nombre décimal, 2 décimales.
Moyenne des notes par commande. AVERAGE ignore les commandes sans avis. Le TREATAS est expliqué plus bas.

### % retard
```dax
% retard =
CALCULATE (
    DIVIDE (
        CALCULATE ( COUNTROWS ( fait_commandes ), fait_commandes[est_en_retard] = TRUE () ),
        CALCULATE ( COUNTROWS ( fait_commandes ), fait_commandes[est_livree] = TRUE () )
    ),
    TREATAS ( VALUES ( fait_ventes[order_id] ), fait_commandes[order_id] )
)
```
Format : pourcentage, 1 décimale.
Part des commandes livrées après la date promise, parmi les commandes livrées.

### % mécontents
```dax
% mécontents =
CALCULATE (
    DIVIDE (
        CALCULATE (
            COUNTROWS ( fait_commandes ),
            fait_commandes[note] <= 2,
            NOT ISBLANK ( fait_commandes[note] )
        ),
        CALCULATE (
            COUNTROWS ( fait_commandes ),
            NOT ISBLANK ( fait_commandes[note] )
        )
    ),
    TREATAS ( VALUES ( fait_ventes[order_id] ), fait_commandes[order_id] )
)
```
Format : pourcentage, 1 décimale.
Part des commandes notées 1 ou 2 sur 5, parmi les commandes qui ont un avis. Le test NOT ISBLANK est nécessaire car, en DAX, une valeur vide est considérée comme inférieure à 2.

### Délai moyen de livraison
```dax
Délai moyen de livraison =
CALCULATE (
    AVERAGE ( fait_commandes[delai_livraison_jours] ),
    TREATAS ( VALUES ( fait_ventes[order_id] ), fait_commandes[order_id] )
)
```
Format : nombre décimal, 1 décimale.
Nombre moyen de jours entre l'achat et la livraison. La colonne n'est remplie que pour les commandes livrées.

## Filtrer les mesures de commande par catégorie et par vendeur

`fait_commandes` n'est reliée ni à `dim_produit` ni à `dim_vendeur`. Sans précaution, la note, le délai, le % retard et le % mécontents ne réagiraient pas à un filtre de catégorie ou de vendeur : ils afficheraient la même valeur partout.

Les quatre mesures sont donc enveloppées dans :
```dax
CALCULATE ( <formule>, TREATAS ( VALUES ( fait_ventes[order_id] ), fait_commandes[order_id] ) )
```
`VALUES ( fait_ventes[order_id] )` récupère les commandes visibles dans `fait_ventes` avec les filtres en cours (catégorie, vendeur, date, client). `TREATAS` applique cette liste comme un filtre sur `fait_commandes[order_id]`. C'est l'équivalent d'une relation virtuelle, sans créer de lien direct entre les deux tables de faits.

Conséquence : ces mesures portent maintenant sur les commandes présentes dans `fait_ventes`, donc hors commandes annulées. La note moyenne globale passe de 4,09 à 4,12. C'est la même valeur que dans l'analyse SQL (Q2 et Q6), qui excluait aussi les annulations. Exemple par catégorie : `bed_bath_table` a une note de 3,97.

## Ajouts pour la page Produits (21/12)

### Colonne calculée Catégorie (table analytics dim_produit)
```dax
Catégorie =
VAR c = SUBSTITUTE ( 'analytics dim_produit'[categorie], "_", " " )
RETURN IF ( c = "", "non renseignée", UPPER ( LEFT ( c, 1 ) ) & MID ( c, 2, 100 ) )
```
Rend les noms lisibles : `bed_bath_table` devient "Bed bath table".

### Part CA top 10 catégories
```dax
Part CA top 10 catégories =
VAR cats = ALLSELECTED ( 'analytics dim_produit'[Catégorie] )
VAR top10 = TOPN ( 10, cats, [CA] )
RETURN DIVIDE ( CALCULATE ( [CA], top10 ), CALCULATE ( [CA], cats ) )
```
Format : pourcentage, 0 décimale. Respecte les segments Année et État. Valeur sans filtre : 62 %.

### CA barre
```dax
CA barre = [CA]
```
Copie de CA utilisée dans le tableau pour afficher seulement la barre de données. Ajouter deux fois la même mesure partage la mise en forme conditionnelle, d'où cette mesure séparée.

## Ajouts pour la page Clients et satisfaction (21/12)

### Format corrigé de deux mesures existantes
`% retard` et `% mécontents` étaient au format Général (elles s'affichaient 0,07 et 0,14). Passées en Pourcentage, 1 décimale : 6,8 % et 13,9 %.

### Colonne calculée Tranche retard (table analytics fait_commandes)
```dax
Tranche retard =
VAR e = 'analytics fait_commandes'[ecart_prevision_jours]
RETURN
    SWITCH (
        TRUE (),
        ISBLANK ( e ), BLANK (),
        e <= 0, "À l'heure",
        e <= 7, "1 à 7 jours",
        e <= 14, "8 à 14 jours",
        "Plus de 14 jours"
    )
```
Mêmes tranches que Q5 dans `sql/03_analyse.sql`. `ecart_prevision_jours` = date de livraison moins date promise, vide si la commande n'est pas livrée : ces commandes ont une tranche vide, retirée par un filtre sur le visuel.

### Colonne calculée Ordre tranche (table analytics fait_commandes)
```dax
Ordre tranche =
VAR e = 'analytics fait_commandes'[ecart_prevision_jours]
RETURN
    SWITCH ( TRUE (), ISBLANK ( e ), BLANK (), e <= 0, 1, e <= 7, 2, e <= 14, 3, 4 )
```
Sert à trier Tranche retard dans l'ordre logique (Outils de colonne, Trier par colonne). Elle est calculée à partir de `ecart_prevision_jours` et non de Tranche retard : une colonne triée par une colonne qui dépend d'elle provoque une erreur de dépendance circulaire.

### Colonne calculée Fidélité (table analytics dim_client)
```dax
Fidélité =
VAR nb =
    CALCULATE (
        DISTINCTCOUNT ( 'analytics fait_ventes'[order_id] ),
        ALLEXCEPT ( 'analytics dim_client', 'analytics dim_client'[customer_unique_id] )
    )
RETURN
    SWITCH ( TRUE (), nb >= 3, "3 ou plus", nb = 2, "2 commandes", nb = 1, "1 commande", "Aucun achat" )
```
`dim_client` a une ligne par `customer_id`, et un vrai client (`customer_unique_id`) peut en avoir plusieurs. ALLEXCEPT garde seulement le filtre sur `customer_unique_id` : on compte donc toutes les commandes du vrai client, pas celles d'une seule ligne. "Aucun achat" concerne les clients qui n'ont que des commandes annulées ; ils n'apparaissent pas dans le graphique car Nb clients ne compte que les clients ayant une vente.
Limite : c'est une colonne, donc calculée une fois sur toute la période. Avec le segment Année, un client est classé selon toutes ses commandes, pas seulement celles de l'année choisie.

### Part des clients
```dax
Part des clients =
DIVIDE (
    [Nb clients],
    CALCULATE ( [Nb clients], ALLSELECTED ( 'analytics dim_client'[Fidélité] ) )
)
```
Format : pourcentage, 1 décimale. Nombre de clients du groupe divisé par le nombre de clients de tous les groupes visibles. Sans filtre : 97,0 % (1 commande), 2,8 % (2 commandes), 0,2 % (3 ou plus).


## Ajouts pour la page Vendeurs (21/12)

### Colonne calculée Vendeur (table analytics dim_vendeur)
```dax
Vendeur = LEFT ( 'analytics dim_vendeur'[seller_id], 8 ) & "…"
```
Identifiant court pour l'affichage. Les 3 095 identifiants courts sont uniques, donc regrouper par cette colonne revient à regrouper par `seller_id`.

### Table calculée Groupes vendeurs
```dax
Groupes vendeurs =
DATATABLE (
    "Groupe", STRING, "Ordre", INTEGER, "Rang min", INTEGER, "Rang max", INTEGER,
    {
        { "Top 10", 1, 0, 10 },
        { "11e à 100e", 2, 10, 100 },
        { "101e à 500e", 3, 100, 500 },
        { "Après le 500e", 4, 500, 100000 }
    }
)
```
Table sans relation avec le reste du modèle : elle fournit seulement les libellés de l'axe et les bornes de rang. Groupe est trié par Ordre (Outils de colonne, Trier par colonne).

### Nb vendeurs actifs
```dax
Nb vendeurs actifs = DISTINCTCOUNT ( 'analytics fait_ventes'[seller_id] )
```
Format : nombre entier, séparateur de milliers. Compté dans les ventes et non dans `dim_vendeur`, pour ne garder que les vendeurs ayant au moins une vente. Sans filtre : 3 053.

### CA moyen par vendeur
```dax
CA moyen par vendeur = DIVIDE ( [CA], [Nb vendeurs actifs] )
```
Format : nombre décimal, 0 décimale, séparateur de milliers. Sans filtre : 4 420 R$.

### Part CA top 10 vendeurs
```dax
Part CA top 10 vendeurs =
VAR vendeurs = ALLSELECTED ( 'analytics dim_vendeur'[Vendeur] )
VAR top10 = TOPN ( 10, vendeurs, [CA] )
RETURN DIVIDE ( CALCULATE ( [CA], top10 ), CALCULATE ( [CA], vendeurs ) )
```
Format : pourcentage, 1 décimale. Même logique que Part CA top 10 catégories. Sans filtre : 13,2 %.

### Top 10 vendeurs sous 4
```dax
Top 10 vendeurs sous 4 =
VAR vendeurs = ALLSELECTED ( 'analytics dim_vendeur'[Vendeur] )
VAR top10 = TOPN ( 10, vendeurs, [CA] )
RETURN
    COUNTROWS ( FILTER ( top10, NOT ISBLANK ( [Note moyenne] ) && [Note moyenne] < 4 ) ) + 0
```
Format : nombre entier. Le NOT ISBLANK écarte les vendeurs sans avis (une valeur vide serait comptée comme inférieure à 4). Le + 0 affiche 0 au lieu d'un vide quand aucun vendeur n'est concerné. Sans filtre : 3.

### Part CA par rang vendeur
```dax
Part CA par rang vendeur =
VAR rang_min = MIN ( 'Groupes vendeurs'[Rang min] )
VAR rang_max = MAX ( 'Groupes vendeurs'[Rang max] )
VAR vendeurs = ALLSELECTED ( 'analytics dim_vendeur'[Vendeur] )
VAR ca_max = CALCULATE ( [CA], TOPN ( rang_max, vendeurs, [CA] ) )
VAR ca_min = IF ( rang_min = 0, 0, CALCULATE ( [CA], TOPN ( rang_min, vendeurs, [CA] ) ) )
RETURN DIVIDE ( ca_max - ca_min, CALCULATE ( [CA], vendeurs ) )
```
Format : pourcentage, 1 décimale. Pour le groupe "11e à 100e" : CA des 100 premiers moins CA des 10 premiers, divisé par le CA total. Le classement est recalculé selon les segments Année et État, contrairement à une colonne calculée qui figerait le rang sur toute la période. Sans filtre : 13,2 % / 32,0 % / 33,1 % / 21,6 %.
