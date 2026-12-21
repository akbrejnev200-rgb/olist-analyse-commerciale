-- =====================================================================
-- 01_controles_qualite.sql
-- État des lieux de la qualité des données brutes (schéma staging).
-- Lecture seule : ce script ne modifie rien.
-- Un seul tableau de résultats : une ligne par contrôle.
-- Exécution : pgAdmin > Query Tool sur la base olist > F5
-- =====================================================================

WITH controles AS (

    -- ---------- 1. Volumétrie ----------
    SELECT 1 AS ordre, 'commandes' AS table_source, 'Nombre de lignes' AS controle,
           COUNT(*) AS valeur
    FROM staging.commandes

    -- ---------- 2. Unicité des clés ----------
    UNION ALL
    SELECT 2, 'commandes', 'Doublons de order_id',
           COUNT(*) - COUNT(DISTINCT order_id)
    FROM staging.commandes

    UNION ALL
    SELECT 3, 'lignes_commande', 'Doublons de (order_id, order_item_id)',
           COUNT(*) - COUNT(DISTINCT (order_id, order_item_id))
    FROM staging.lignes_commande

    UNION ALL
    SELECT 4, 'produits', 'Doublons de product_id',
           COUNT(*) - COUNT(DISTINCT product_id)
    FROM staging.produits

    UNION ALL
    SELECT 5, 'avis', 'Doublons de review_id',
           COUNT(*) - COUNT(DISTINCT review_id)
    FROM staging.avis

    UNION ALL
    SELECT 6, 'avis', 'Commandes ayant plusieurs avis',
           COUNT(*)
    FROM (SELECT order_id FROM staging.avis GROUP BY order_id HAVING COUNT(*) > 1) t

    UNION ALL
    SELECT 7, 'geolocalisation', 'Lignes en double exact',
           COUNT(*) - (SELECT COUNT(*) FROM (SELECT DISTINCT * FROM staging.geolocalisation) d)
    FROM staging.geolocalisation

    UNION ALL
    SELECT 8, 'geolocalisation', 'Codes postaux distincts',
           COUNT(DISTINCT geolocation_zip_code_prefix)
    FROM staging.geolocalisation

    -- ---------- 3. Clients ----------
    UNION ALL
    SELECT 9, 'clients', 'customer_id distincts (1 par commande)',
           COUNT(DISTINCT customer_id)
    FROM staging.clients

    UNION ALL
    SELECT 10, 'clients', 'customer_unique_id distincts (vrais clients)',
           COUNT(DISTINCT customer_unique_id)
    FROM staging.clients

    -- ---------- 4. Statuts et dates des commandes ----------
    UNION ALL
    SELECT 11, 'commandes', 'Statut : ' || order_status, COUNT(*)
    FROM staging.commandes
    GROUP BY order_status

    UNION ALL
    SELECT 12, 'commandes', 'Livrées sans date de livraison client',
           COUNT(*)
    FROM staging.commandes
    WHERE order_status = 'delivered'
      AND NULLIF(order_delivered_customer_date, '') IS NULL

    UNION ALL
    SELECT 13, 'commandes', 'Livraison client antérieure à l''achat',
           COUNT(*)
    FROM staging.commandes
    WHERE NULLIF(order_delivered_customer_date, '')::timestamp
        < order_purchase_timestamp::timestamp

    UNION ALL
    SELECT 14, 'commandes', 'Remise transporteur antérieure à l''achat',
           COUNT(*)
    FROM staging.commandes
    WHERE NULLIF(order_delivered_carrier_date, '')::timestamp
        < order_purchase_timestamp::timestamp

    UNION ALL
    SELECT 15, 'commandes', 'Première commande (AAAAMMJJ)',
           TO_CHAR(MIN(order_purchase_timestamp::timestamp), 'YYYYMMDD')::bigint
    FROM staging.commandes

    UNION ALL
    SELECT 16, 'commandes', 'Dernière commande (AAAAMMJJ)',
           TO_CHAR(MAX(order_purchase_timestamp::timestamp), 'YYYYMMDD')::bigint
    FROM staging.commandes

    -- ---------- 5. Produits et catégories ----------
    UNION ALL
    SELECT 17, 'produits', 'Produits sans catégorie',
           COUNT(*)
    FROM staging.produits
    WHERE NULLIF(product_category_name, '') IS NULL

    UNION ALL
    SELECT 18, 'produits', 'Catégories sans traduction anglaise',
           COUNT(DISTINCT p.product_category_name)
    FROM staging.produits p
    LEFT JOIN staging.traduction_categories t
           ON t.product_category_name = p.product_category_name
    WHERE NULLIF(p.product_category_name, '') IS NOT NULL
      AND t.product_category_name IS NULL

    -- ---------- 6. Montants ----------
    UNION ALL
    SELECT 19, 'lignes_commande', 'Prix nuls ou négatifs',
           COUNT(*)
    FROM staging.lignes_commande
    WHERE price::numeric <= 0

    UNION ALL
    SELECT 20, 'paiements', 'Type de paiement : ' || payment_type, COUNT(*)
    FROM staging.paiements
    GROUP BY payment_type

    UNION ALL
    SELECT 21, 'paiements', 'Paiements à 0',
           COUNT(*)
    FROM staging.paiements
    WHERE payment_value::numeric = 0

    -- ---------- 7. Intégrité référentielle ----------
    UNION ALL
    SELECT 22, 'lignes_commande', 'Commandes inconnues dans commandes',
           COUNT(*)
    FROM staging.lignes_commande l
    LEFT JOIN staging.commandes c ON c.order_id = l.order_id
    WHERE c.order_id IS NULL

    UNION ALL
    SELECT 23, 'lignes_commande', 'Produits inconnus dans produits',
           COUNT(*)
    FROM staging.lignes_commande l
    LEFT JOIN staging.produits p ON p.product_id = l.product_id
    WHERE p.product_id IS NULL

    UNION ALL
    SELECT 24, 'commandes', 'Commandes sans aucune ligne article',
           COUNT(*)
    FROM staging.commandes c
    LEFT JOIN staging.lignes_commande l ON l.order_id = c.order_id
    WHERE l.order_id IS NULL

    UNION ALL
    SELECT 25, 'commandes', 'Commandes sans paiement',
           COUNT(*)
    FROM staging.commandes c
    LEFT JOIN staging.paiements p ON p.order_id = c.order_id
    WHERE p.order_id IS NULL

    UNION ALL
    SELECT 26, 'commandes', 'Commandes sans avis',
           COUNT(*)
    FROM staging.commandes c
    LEFT JOIN staging.avis a ON a.order_id = c.order_id
    WHERE a.order_id IS NULL

    UNION ALL
    SELECT 27, 'clients', 'Codes postaux absents de la géolocalisation',
           COUNT(DISTINCT cl.customer_zip_code_prefix)
    FROM staging.clients cl
    LEFT JOIN (SELECT DISTINCT geolocation_zip_code_prefix FROM staging.geolocalisation) g
           ON g.geolocation_zip_code_prefix = cl.customer_zip_code_prefix
    WHERE g.geolocation_zip_code_prefix IS NULL
)
SELECT table_source, controle, valeur
FROM controles
ORDER BY ordre, controle;
