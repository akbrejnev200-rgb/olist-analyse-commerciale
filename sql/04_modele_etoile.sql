-- =====================================================================
-- 04_modele_etoile.sql
-- Étape 5 : modèle en étoile (schéma analytics) construit à partir de clean.
-- Rejouable : le schéma analytics est entièrement recréé à chaque exécution.
-- Exécution : pgAdmin > Query Tool sur la base olist > F5
--
-- Pourquoi un modèle en étoile ?
-- Power BI est fait pour lire des tables de faits (les événements que l'on
-- mesure : ventes, commandes) entourées de tables de dimensions (les axes
-- d'analyse : quand, quoi, qui, où). Les filtres partent des dimensions et
-- descendent vers les faits. Les mesures DAX restent simples et rapides.
--
-- Ici on a deux tables de faits qui partagent les mêmes dimensions
-- (on parle de "constellation") :
--   fait_ventes     : 1 ligne par article vendu    : CA, catégories, vendeurs
--   fait_commandes  : 1 ligne par commande         : notes, retards, délais
-- On sépare les deux car une note ou un retard concerne la commande entière.
-- Si on les mettait sur les lignes articles, une commande de 3 articles
-- compterait 3 fois dans la note moyenne (le piège vu en contrôle qualité).
--
-- Dimensions : dim_date, dim_produit, dim_client, dim_vendeur.
-- =====================================================================

DROP SCHEMA IF EXISTS analytics CASCADE;
CREATE SCHEMA analytics;

-- ---------------------------------------------------------------------
-- dim_date : calendrier
-- Une ligne par jour, sans trou, sur des années complètes (2016 à 2018).
-- Power BI a besoin d'un calendrier continu pour les calculs dans le temps
-- (cumul annuel, comparaison avec l'année précédente). S'il manquait les
-- jours sans commande, ces fonctions donneraient des résultats faux.
-- La clé est la date elle-même : c'est le type que Power BI reconnaît
-- directement comme table de dates.
-- ---------------------------------------------------------------------
CREATE TABLE analytics.dim_date AS
SELECT
    d::date                                   AS date,
    EXTRACT(YEAR    FROM d)::int              AS annee,
    EXTRACT(QUARTER FROM d)::int              AS trimestre,
    'T' || EXTRACT(QUARTER FROM d)::int       AS trimestre_libelle,
    EXTRACT(MONTH   FROM d)::int              AS mois,
    (ARRAY['janvier','février','mars','avril','mai','juin','juillet',
           'août','septembre','octobre','novembre','décembre'])
        [EXTRACT(MONTH FROM d)::int]          AS nom_mois,
    TO_CHAR(d, 'YYYY-MM')                     AS annee_mois,
    EXTRACT(ISODOW  FROM d)::int              AS jour_semaine,      -- 1 = lundi
    (ARRAY['lundi','mardi','mercredi','jeudi','vendredi','samedi','dimanche'])
        [EXTRACT(ISODOW FROM d)::int]         AS nom_jour,
    (EXTRACT(ISODOW FROM d) >= 6)             AS est_week_end
FROM GENERATE_SERIES(
        DATE_TRUNC('year', (SELECT MIN(date_achat) FROM clean.commandes)),
        DATE_TRUNC('year', (SELECT MAX(date_achat) FROM clean.commandes))
            + INTERVAL '1 year - 1 day',
        INTERVAL '1 day') AS d;

ALTER TABLE analytics.dim_date ADD PRIMARY KEY (date);

-- ---------------------------------------------------------------------
-- dim_produit
-- Catégorie en anglais (déjà traduite dans clean.produits), la catégorie
-- d'origine en portugais, et les caractéristiques physiques, utiles pour
-- expliquer les frais de port.
-- ---------------------------------------------------------------------
CREATE TABLE analytics.dim_produit AS
SELECT
    product_id,
    categorie,
    categorie_pt,
    nb_photos,
    poids_g,
    longueur_cm,
    hauteur_cm,
    largeur_cm
FROM clean.produits;

ALTER TABLE analytics.dim_produit ADD PRIMARY KEY (product_id);

-- ---------------------------------------------------------------------
-- dim_client
-- Clé : customer_id (c'est la clé présente dans les commandes).
-- On garde aussi customer_unique_id, le vrai client : dans Power BI,
-- DISTINCTCOUNT(customer_unique_id) donne le nombre réel de clients et
-- permet de calculer le taux de réachat.
-- Pourquoi ne pas prendre customer_unique_id comme clé ? Un même client
-- peut avoir commandé depuis deux adresses. Avec customer_id, chaque
-- commande garde la ville et l'État où elle a été livrée.
-- Latitude et longitude viennent de la géolocalisation nettoyée (pour la
-- carte). Elles sont vides pour les codes postaux inconnus.
-- ---------------------------------------------------------------------
CREATE TABLE analytics.dim_client AS
SELECT
    c.customer_id,
    c.customer_unique_id,
    c.code_postal,
    c.ville,
    c.etat,
    g.latitude,
    g.longitude
FROM clean.clients c
LEFT JOIN clean.geolocalisation g ON g.code_postal = c.code_postal;

ALTER TABLE analytics.dim_client ADD PRIMARY KEY (customer_id);

-- ---------------------------------------------------------------------
-- dim_vendeur
-- ---------------------------------------------------------------------
CREATE TABLE analytics.dim_vendeur AS
SELECT
    v.seller_id,
    v.code_postal,
    v.ville,
    v.etat,
    g.latitude,
    g.longitude
FROM clean.vendeurs v
LEFT JOIN clean.geolocalisation g ON g.code_postal = v.code_postal;

ALTER TABLE analytics.dim_vendeur ADD PRIMARY KEY (seller_id);

-- ---------------------------------------------------------------------
-- fait_ventes : grain = 1 article vendu
-- Les commandes annulées ou indisponibles sont exclues : c'est la règle
-- de calcul du CA décidée à l'étape 4. Ainsi SUM(prix) = CA, sans filtre
-- à ajouter dans chaque mesure DAX.
-- date_achat est stockée en date (sans l'heure) pour se relier à dim_date.
-- ---------------------------------------------------------------------
CREATE TABLE analytics.fait_ventes AS
SELECT
    l.order_id,
    l.numero_article,
    c.date_achat::date      AS date_achat,
    c.customer_id,
    l.product_id,
    l.seller_id,
    l.prix,
    l.frais_port
FROM clean.lignes_commande l
JOIN clean.commandes c ON c.order_id = l.order_id
WHERE NOT c.est_annulee;

ALTER TABLE analytics.fait_ventes ADD PRIMARY KEY (order_id, numero_article);

-- ---------------------------------------------------------------------
-- fait_commandes : grain = 1 commande
-- Toutes les commandes sont gardées, y compris les annulées : cela permet
-- de mesurer le taux d'annulation. Les mesures de satisfaction et de
-- livraison filtrent avec est_livree ou est_annulee.
-- La note vient de clean.avis (1 avis maximum par commande) ; elle est
-- vide si le client n'a pas laissé d'avis.
-- ---------------------------------------------------------------------
CREATE TABLE analytics.fait_commandes AS
SELECT
    c.order_id,
    c.date_achat::date        AS date_achat,
    c.customer_id,
    c.statut,
    c.est_annulee,
    c.est_livree,
    c.est_en_retard,
    c.delai_livraison_jours,
    c.ecart_prevision_jours,
    a.note
FROM clean.commandes c
LEFT JOIN clean.avis a ON a.order_id = c.order_id;

ALTER TABLE analytics.fait_commandes ADD PRIMARY KEY (order_id);

-- ---------------------------------------------------------------------
-- Clés étrangères : chaque ligne de fait doit retrouver sa dimension.
-- Si une seule ligne était orpheline, la création échouerait ici.
-- Power BI détectera aussi ces relations à l'import.
-- ---------------------------------------------------------------------
ALTER TABLE analytics.fait_ventes
    ADD FOREIGN KEY (date_achat)  REFERENCES analytics.dim_date (date),
    ADD FOREIGN KEY (customer_id) REFERENCES analytics.dim_client (customer_id),
    ADD FOREIGN KEY (product_id)  REFERENCES analytics.dim_produit (product_id),
    ADD FOREIGN KEY (seller_id)   REFERENCES analytics.dim_vendeur (seller_id),
    ADD FOREIGN KEY (order_id)    REFERENCES analytics.fait_commandes (order_id);

ALTER TABLE analytics.fait_commandes
    ADD FOREIGN KEY (date_achat)  REFERENCES analytics.dim_date (date),
    ADD FOREIGN KEY (customer_id) REFERENCES analytics.dim_client (customer_id);

ANALYZE;

-- =====================================================================
-- Contrôles
-- =====================================================================

-- 1. Nombre de lignes de chaque table
SELECT 'dim_date' AS table_analytics, COUNT(*) AS nb_lignes FROM analytics.dim_date
UNION ALL SELECT 'dim_produit',    COUNT(*) FROM analytics.dim_produit
UNION ALL SELECT 'dim_client',     COUNT(*) FROM analytics.dim_client
UNION ALL SELECT 'dim_vendeur',    COUNT(*) FROM analytics.dim_vendeur
UNION ALL SELECT 'fait_ventes',    COUNT(*) FROM analytics.fait_ventes
UNION ALL SELECT 'fait_commandes', COUNT(*) FROM analytics.fait_commandes;

-- 2. Le calendrier n'a pas de trou : nb de jours = écart entre première et dernière date + 1
SELECT COUNT(*) AS nb_jours,
       MAX(date) - MIN(date) + 1 AS nb_jours_attendus,
       MIN(date) AS debut, MAX(date) AS fin
FROM analytics.dim_date;

-- 3. Le CA du modèle est identique à celui de l'analyse Q1
--    (janvier 2017 à août 2018) : les deux colonnes doivent être égales.
SELECT
    (SELECT SUM(prix) FROM analytics.fait_ventes
      WHERE date_achat BETWEEN DATE '2017-01-01' AND DATE '2018-08-31')       AS ca_modele,
    (SELECT SUM(l.prix)
       FROM clean.lignes_commande l
       JOIN clean.commandes c ON c.order_id = l.order_id
      WHERE NOT c.est_annulee
        AND c.date_achat >= DATE '2017-01-01'
        AND c.date_achat <  DATE '2018-09-01')                                 AS ca_analyse_q1;

-- 4. Les notes du modèle redonnent le résultat de Q5
SELECT est_en_retard,
       COUNT(note)               AS nb_commandes_notees,
       ROUND(AVG(note), 2)       AS note_moyenne
FROM analytics.fait_commandes
WHERE est_livree
GROUP BY est_en_retard;
