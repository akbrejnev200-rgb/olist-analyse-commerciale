-- =====================================================================
-- 02_nettoyage.sql
-- Couche "clean" : tables typées et nettoyées à partir de staging.
-- Architecture : staging (brut) -> clean (propre) -> analytics (modèle en étoile)
-- Rejouable : le schéma clean est entièrement recréé à chaque exécution.
-- Exécution : pgAdmin > Query Tool sur la base olist > F5
--
-- Règles de nettoyage (issues de 01_controles_qualite.sql) :
--   R1. Toutes les colonnes sont typées (dates, numériques) ; '' devient NULL.
--   R2. Toutes les commandes sont conservées, quel que soit leur statut.
--       Des indicateurs (est_livree, est_annulee) permettent de filtrer
--       dans l'analyse au lieu de supprimer des données.
--   R3. 8 commandes "delivered" sans date de livraison : est_livree = FALSE.
--   R4. 166 dates de remise transporteur antérieures à l'achat : mises à NULL
--       (incohérentes, et non utilisées dans les calculs de délai).
--   R5. 610 produits sans catégorie : catégorie 'sans_categorie'.
--   R6. 2 catégories sans traduction : traduction ajoutée manuellement.
--   R7. Avis : 547 commandes ont plusieurs avis -> on garde le plus récent,
--       pour obtenir 1 avis maximum par commande.
--   R8. Géolocalisation : 1 ligne par code postal (coordonnées moyennes),
--       en écartant les points situés hors du Brésil.
--   R9. Clés étrangères entre les tables clean (intégrité garantie).
-- =====================================================================

DROP SCHEMA IF EXISTS clean CASCADE;
CREATE SCHEMA clean;

-- ---------------------------------------------------------------------
-- Commandes (R1, R2, R3, R4)
-- ---------------------------------------------------------------------
CREATE TABLE clean.commandes AS
WITH typee AS (
    SELECT
        order_id,
        customer_id,
        order_status                                              AS statut,
        order_purchase_timestamp::timestamp                       AS date_achat,
        NULLIF(order_approved_at, '')::timestamp                  AS date_validation,
        NULLIF(order_delivered_carrier_date, '')::timestamp       AS date_remise_transporteur,
        NULLIF(order_delivered_customer_date, '')::timestamp      AS date_livraison,
        NULLIF(order_estimated_delivery_date, '')::timestamp::date AS date_livraison_prevue
    FROM staging.commandes
)
SELECT
    order_id,
    customer_id,
    statut,
    date_achat,
    date_validation,
    CASE WHEN date_remise_transporteur < date_achat THEN NULL
         ELSE date_remise_transporteur END                        AS date_remise_transporteur,
    date_livraison,
    date_livraison_prevue,
    (statut = 'delivered' AND date_livraison IS NOT NULL)         AS est_livree,
    (statut IN ('canceled', 'unavailable'))                       AS est_annulee,
    -- délais calculés uniquement pour les commandes réellement livrées
    CASE WHEN statut = 'delivered' AND date_livraison IS NOT NULL
         THEN date_livraison::date - date_achat::date END         AS delai_livraison_jours,
    CASE WHEN statut = 'delivered' AND date_livraison IS NOT NULL
         THEN date_livraison::date - date_livraison_prevue END    AS ecart_prevision_jours,
    CASE WHEN statut = 'delivered' AND date_livraison IS NOT NULL
         THEN date_livraison::date > date_livraison_prevue END    AS est_en_retard
FROM typee;

ALTER TABLE clean.commandes ADD PRIMARY KEY (order_id);

-- ---------------------------------------------------------------------
-- Lignes de commande (R1)
-- ---------------------------------------------------------------------
CREATE TABLE clean.lignes_commande AS
SELECT
    order_id,
    order_item_id::int                     AS numero_article,
    product_id,
    seller_id,
    shipping_limit_date::timestamp         AS date_limite_expedition,
    price::numeric(10, 2)                  AS prix,
    freight_value::numeric(10, 2)          AS frais_port
FROM staging.lignes_commande;

ALTER TABLE clean.lignes_commande ADD PRIMARY KEY (order_id, numero_article);

-- ---------------------------------------------------------------------
-- Clients (R1)
-- customer_id = 1 identifiant par commande ; customer_unique_id = vrai client.
-- ---------------------------------------------------------------------
CREATE TABLE clean.clients AS
SELECT
    customer_id,
    customer_unique_id,
    customer_zip_code_prefix               AS code_postal,
    customer_city                          AS ville,
    customer_state                         AS etat
FROM staging.clients;

ALTER TABLE clean.clients ADD PRIMARY KEY (customer_id);

-- ---------------------------------------------------------------------
-- Produits (R1, R5, R6)
-- ---------------------------------------------------------------------
CREATE TABLE clean.produits AS
WITH traductions AS (
    SELECT product_category_name, product_category_name_english
    FROM staging.traduction_categories
    UNION ALL
    SELECT * FROM (VALUES
        ('pc_gamer', 'pc_gamer'),
        ('portateis_cozinha_e_preparadores_de_alimentos', 'portable_kitchen_food_processors')
    ) AS ajouts(product_category_name, product_category_name_english)
)
SELECT
    p.product_id,
    COALESCE(NULLIF(p.product_category_name, ''), 'sans_categorie')            AS categorie_pt,
    COALESCE(t.product_category_name_english,
             NULLIF(p.product_category_name, ''), 'sans_categorie')            AS categorie,
    NULLIF(p.product_photos_qty, '')::int                                       AS nb_photos,
    NULLIF(p.product_weight_g, '')::numeric                                     AS poids_g,
    NULLIF(p.product_length_cm, '')::numeric                                    AS longueur_cm,
    NULLIF(p.product_height_cm, '')::numeric                                    AS hauteur_cm,
    NULLIF(p.product_width_cm, '')::numeric                                     AS largeur_cm
FROM staging.produits p
LEFT JOIN traductions t ON t.product_category_name = p.product_category_name;

ALTER TABLE clean.produits ADD PRIMARY KEY (product_id);

-- ---------------------------------------------------------------------
-- Vendeurs (R1)
-- ---------------------------------------------------------------------
CREATE TABLE clean.vendeurs AS
SELECT
    seller_id,
    seller_zip_code_prefix                 AS code_postal,
    seller_city                            AS ville,
    seller_state                           AS etat
FROM staging.vendeurs;

ALTER TABLE clean.vendeurs ADD PRIMARY KEY (seller_id);

-- ---------------------------------------------------------------------
-- Paiements (R1)
-- 'not_defined' (3 lignes, montants à 0) est conservé tel quel.
-- ---------------------------------------------------------------------
CREATE TABLE clean.paiements AS
SELECT
    order_id,
    payment_sequential::int                AS numero_paiement,
    payment_type                           AS type_paiement,
    payment_installments::int              AS nb_echeances,
    payment_value::numeric(10, 2)          AS montant
FROM staging.paiements;

ALTER TABLE clean.paiements ADD PRIMARY KEY (order_id, numero_paiement);

-- ---------------------------------------------------------------------
-- Avis (R1, R7) : 1 avis maximum par commande, le plus récent
-- ---------------------------------------------------------------------
CREATE TABLE clean.avis AS
WITH classes AS (
    SELECT
        review_id,
        order_id,
        review_score::int                                 AS note,
        NULLIF(review_comment_title, '')                  AS titre_commentaire,
        NULLIF(review_comment_message, '')                AS commentaire,
        review_creation_date::timestamp                   AS date_avis,
        NULLIF(review_answer_timestamp, '')::timestamp    AS date_reponse,
        ROW_NUMBER() OVER (
            PARTITION BY order_id
            ORDER BY review_creation_date::timestamp DESC,
                     NULLIF(review_answer_timestamp, '')::timestamp DESC NULLS LAST,
                     review_id
        ) AS rang
    FROM staging.avis
)
SELECT review_id, order_id, note, titre_commentaire, commentaire, date_avis, date_reponse,
       (commentaire IS NOT NULL) AS a_commentaire
FROM classes
WHERE rang = 1;

ALTER TABLE clean.avis ADD PRIMARY KEY (order_id);

-- ---------------------------------------------------------------------
-- Géolocalisation (R8) : 1 ligne par code postal
-- Bornes approximatives du Brésil : latitude -34 à 5.5, longitude -74 à -34
-- ---------------------------------------------------------------------
CREATE TABLE clean.geolocalisation AS
SELECT
    geolocation_zip_code_prefix                                AS code_postal,
    ROUND(AVG(geolocation_lat::numeric), 6)                    AS latitude,
    ROUND(AVG(geolocation_lng::numeric), 6)                    AS longitude,
    MODE() WITHIN GROUP (ORDER BY geolocation_city)            AS ville,
    MODE() WITHIN GROUP (ORDER BY geolocation_state)           AS etat
FROM staging.geolocalisation
WHERE geolocation_lat::numeric BETWEEN -34 AND 5.5
  AND geolocation_lng::numeric BETWEEN -74 AND -34
GROUP BY geolocation_zip_code_prefix;

ALTER TABLE clean.geolocalisation ADD PRIMARY KEY (code_postal);

-- ---------------------------------------------------------------------
-- Clés étrangères (ajout du 15/12) : documentent les relations entre tables
-- et garantissent qu'aucune ligne ne pointe vers une commande, un client,
-- un produit ou un vendeur inexistant. Power BI les reprendra aussi.
-- ---------------------------------------------------------------------
ALTER TABLE clean.commandes       ADD FOREIGN KEY (customer_id) REFERENCES clean.clients (customer_id);
ALTER TABLE clean.lignes_commande ADD FOREIGN KEY (order_id)    REFERENCES clean.commandes (order_id);
ALTER TABLE clean.lignes_commande ADD FOREIGN KEY (product_id)  REFERENCES clean.produits (product_id);
ALTER TABLE clean.lignes_commande ADD FOREIGN KEY (seller_id)   REFERENCES clean.vendeurs (seller_id);
ALTER TABLE clean.paiements       ADD FOREIGN KEY (order_id)    REFERENCES clean.commandes (order_id);
ALTER TABLE clean.avis            ADD FOREIGN KEY (order_id)    REFERENCES clean.commandes (order_id);

-- Met à jour les statistiques (utile pour l'optimiseur et pour pg_stat_user_tables)
ANALYZE;

-- ---------------------------------------------------------------------
-- Bilan : nombre de lignes avant / après nettoyage
-- ---------------------------------------------------------------------
SELECT 'commandes' AS table_clean,
       (SELECT COUNT(*) FROM staging.commandes)       AS lignes_staging,
       (SELECT COUNT(*) FROM clean.commandes)         AS lignes_clean
UNION ALL SELECT 'lignes_commande',
       (SELECT COUNT(*) FROM staging.lignes_commande),
       (SELECT COUNT(*) FROM clean.lignes_commande)
UNION ALL SELECT 'clients',
       (SELECT COUNT(*) FROM staging.clients),
       (SELECT COUNT(*) FROM clean.clients)
UNION ALL SELECT 'produits',
       (SELECT COUNT(*) FROM staging.produits),
       (SELECT COUNT(*) FROM clean.produits)
UNION ALL SELECT 'vendeurs',
       (SELECT COUNT(*) FROM staging.vendeurs),
       (SELECT COUNT(*) FROM clean.vendeurs)
UNION ALL SELECT 'paiements',
       (SELECT COUNT(*) FROM staging.paiements),
       (SELECT COUNT(*) FROM clean.paiements)
UNION ALL SELECT 'avis',
       (SELECT COUNT(*) FROM staging.avis),
       (SELECT COUNT(*) FROM clean.avis)
UNION ALL SELECT 'geolocalisation',
       (SELECT COUNT(*) FROM staging.geolocalisation),
       (SELECT COUNT(*) FROM clean.geolocalisation)
UNION ALL SELECT 'commandes livrées',
       NULL,
       (SELECT COUNT(*) FROM clean.commandes WHERE est_livree)
UNION ALL SELECT 'commandes livrées en retard',
       NULL,
       (SELECT COUNT(*) FROM clean.commandes WHERE est_en_retard)
UNION ALL SELECT 'produits sans catégorie',
       NULL,
       (SELECT COUNT(*) FROM clean.produits WHERE categorie = 'sans_categorie');
