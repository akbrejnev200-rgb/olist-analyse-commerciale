-- =====================================================================
-- 03_analyse.sql
-- Étape 4 : analyse SQL, une requête par question métier.
-- Source : schéma clean (produit par 02_nettoyage.sql).
-- Exécution : pgAdmin > Query Tool sur la base olist > sélectionner une
--             requête > F5 (ou exécuter tout le script).
--
-- Règles de calcul retenues :
--   - CA = somme de lignes_commande.prix (frais de port exclus),
--     hors commandes annulées ou indisponibles (est_annulee = FALSE).
--   - Volume = nombre de commandes distinctes.
--   - Analyse mensuelle de janvier 2017 à août 2018 (mois incomplets exclus).
--   - Avis : 1 avis par commande (le plus récent, cf. nettoyage R7).
--   - Géographie : par État du client.
-- =====================================================================


-- ---------------------------------------------------------------------
-- Q1. Croissance : le CA progresse-t-il ? Quels mois tirent les ventes ?
-- CA, nombre de commandes et panier moyen par mois.
-- ---------------------------------------------------------------------
WITH ventes AS (
    SELECT c.order_id,
           DATE_TRUNC('month', c.date_achat)::date AS mois,
           SUM(l.prix)                              AS montant_commande
    FROM clean.commandes c
    JOIN clean.lignes_commande l ON l.order_id = c.order_id
    WHERE NOT c.est_annulee
      AND c.date_achat >= DATE '2017-01-01'
      AND c.date_achat <  DATE '2018-09-01'
    GROUP BY c.order_id, DATE_TRUNC('month', c.date_achat)
)
SELECT mois,
       ROUND(SUM(montant_commande), 2)                 AS ca,
       COUNT(*)                                        AS nb_commandes,
       ROUND(SUM(montant_commande) / COUNT(*), 2)      AS panier_moyen
FROM ventes
GROUP BY mois
ORDER BY mois;

-- Q1 bis : comparaison janvier-août 2018 vs janvier-août 2017
WITH ventes AS (
    SELECT c.order_id,
           EXTRACT(YEAR FROM c.date_achat)::int AS annee,
           SUM(l.prix)                          AS montant_commande
    FROM clean.commandes c
    JOIN clean.lignes_commande l ON l.order_id = c.order_id
    WHERE NOT c.est_annulee
      AND EXTRACT(MONTH FROM c.date_achat) BETWEEN 1 AND 8
      AND EXTRACT(YEAR  FROM c.date_achat) IN (2017, 2018)
    GROUP BY c.order_id, EXTRACT(YEAR FROM c.date_achat)
)
SELECT annee,
       ROUND(SUM(montant_commande), 2)            AS ca,
       COUNT(*)                                   AS nb_commandes,
       ROUND(SUM(montant_commande) / COUNT(*), 2) AS panier_moyen
FROM ventes
GROUP BY annee
ORDER BY annee;


-- ---------------------------------------------------------------------
-- Q2. Produits : quelles catégories rapportent le plus, lesquelles déçoivent ?
-- CA, commandes, prix moyen, part du CA et note moyenne par catégorie.
-- ---------------------------------------------------------------------
WITH lignes AS (
    SELECT p.categorie, l.order_id, l.prix
    FROM clean.lignes_commande l
    JOIN clean.commandes c ON c.order_id = l.order_id
    JOIN clean.produits  p ON p.product_id = l.product_id
    WHERE NOT c.est_annulee
),
par_categorie AS (
    SELECT categorie,
           SUM(prix)                AS ca,
           COUNT(DISTINCT order_id) AS nb_commandes,
           AVG(prix)                AS prix_moyen
    FROM lignes
    GROUP BY categorie
),
notes AS (
    -- note calculée par commande (et non par article) pour ne pas
    -- surpondérer les commandes de plusieurs articles
    SELECT x.categorie, AVG(a.note) AS note_moyenne
    FROM (SELECT DISTINCT categorie, order_id FROM lignes) x
    JOIN clean.avis a ON a.order_id = x.order_id
    GROUP BY x.categorie
)
SELECT pc.categorie,
       ROUND(pc.ca, 2)                                   AS ca,
       pc.nb_commandes,
       ROUND(pc.prix_moyen, 2)                           AS prix_moyen,
       ROUND(100 * pc.ca / SUM(pc.ca) OVER (), 1)        AS part_ca_pct,
       ROUND(100 * SUM(pc.ca) OVER (ORDER BY pc.ca DESC)
                 / SUM(pc.ca) OVER (), 1)                AS part_ca_cumulee_pct,
       ROUND(n.note_moyenne, 2)                          AS note_moyenne
FROM par_categorie pc
LEFT JOIN notes n ON n.categorie = pc.categorie
ORDER BY pc.ca DESC;


-- ---------------------------------------------------------------------
-- Q3. Clients : nos clients reviennent-ils ?
-- Taux de réachat = part des vrais clients (customer_unique_id)
-- ayant passé au moins 2 commandes.
-- ---------------------------------------------------------------------
WITH commandes_par_client AS (
    SELECT cl.customer_unique_id,
           COUNT(DISTINCT c.order_id) AS nb_commandes
    FROM clean.commandes c
    JOIN clean.clients cl ON cl.customer_id = c.customer_id
    WHERE NOT c.est_annulee
    GROUP BY cl.customer_unique_id
)
SELECT COUNT(*)                                          AS nb_clients,
       COUNT(*) FILTER (WHERE nb_commandes >= 2)         AS nb_clients_recurrents,
       ROUND(100.0 * COUNT(*) FILTER (WHERE nb_commandes >= 2)
                   / COUNT(*), 2)                        AS taux_reachat_pct
FROM commandes_par_client;


-- ---------------------------------------------------------------------
-- Q4. Géographie : où sont nos clients, où perd-on en satisfaction ?
-- Par État : commandes, CA, délai moyen, % de retard,
-- frais de port en % du prix, note moyenne.
-- ---------------------------------------------------------------------
WITH montants AS (
    SELECT order_id, SUM(prix) AS prix, SUM(frais_port) AS frais_port
    FROM clean.lignes_commande
    GROUP BY order_id
)
SELECT cl.etat,
       COUNT(*)                                               AS nb_commandes,
       ROUND(SUM(m.prix), 2)                                  AS ca,
       ROUND(AVG(c.delai_livraison_jours), 1)                 AS delai_moyen_jours,
       ROUND(100.0 * COUNT(*) FILTER (WHERE c.est_en_retard)
                   / NULLIF(COUNT(*) FILTER (WHERE c.est_livree), 0), 1)
                                                              AS pct_retard,
       ROUND(100 * SUM(m.frais_port) / SUM(m.prix), 1)        AS frais_port_pct_prix,
       ROUND(AVG(a.note), 2)                                  AS note_moyenne
FROM clean.commandes c
JOIN clean.clients cl ON cl.customer_id = c.customer_id
JOIN montants m       ON m.order_id = c.order_id
LEFT JOIN clean.avis a ON a.order_id = c.order_id
WHERE NOT c.est_annulee
GROUP BY cl.etat
ORDER BY nb_commandes DESC;

-- =====================================================================
-- Q5 : les retards de livraison font-ils baisser la note client ? (18/12)
-- Résultat : à l'heure 4,29 / 9,3 % mécontents ; en retard 2,27 / 62,4 %.
-- Par tranche : 1-7 j 2,72 / 49,4 % ; 8-14 j 1,67 / 80,2 % ; >14 j 1,72 / 78,4 %.
-- Conclusion : un retard multiplie par ~6,7 le risque de mauvaise note ;
-- dès 8 jours de retard, 4 clients sur 5 sont mécontents (plateau ensuite).
-- =====================================================================
SELECT c.est_en_retard,
       COUNT(*)                                                     AS nb_commandes,
       ROUND(AVG(a.note), 2)                                        AS note_moyenne,
       ROUND(AVG(CASE WHEN a.note <= 2 THEN 1 ELSE 0 END) * 100, 1) AS pct_mecontents
FROM clean.commandes c
JOIN clean.avis a ON a.order_id = c.order_id
WHERE c.est_livree
GROUP BY c.est_en_retard;

SELECT CASE
         WHEN c.ecart_prevision_jours <= 0  THEN '1. À l''heure'
         WHEN c.ecart_prevision_jours <= 7  THEN '2. 1 à 7 jours'
         WHEN c.ecart_prevision_jours <= 14 THEN '3. 8 à 14 jours'
         ELSE '4. Plus de 14 jours'
       END                                                          AS tranche_retard,
       COUNT(*)                                                     AS nb_commandes,
       ROUND(AVG(a.note), 2)                                        AS note_moyenne,
       ROUND(AVG(CASE WHEN a.note <= 2 THEN 1 ELSE 0 END) * 100, 1) AS pct_mecontents
FROM clean.commandes c
JOIN clean.avis a ON a.order_id = c.order_id
WHERE c.est_livree
GROUP BY tranche_retard
ORDER BY tranche_retard;

-- =====================================================================
-- Q6 : top 10 vendeurs par CA, note et part du CA (18/12)
-- Résultat : le top 10 = 13,2 % du CA seulement (pas de dépendance forte).
-- Deux profils : gros panier (53243585..., 358 cmd, ~622 R$/cmd) vs volume
-- (4a3ca931..., 1 804 cmd). Point de vigilance : 7c67e144... (5e CA) note 3,49.
-- =====================================================================
WITH ventes_vendeur AS (
    SELECT l.seller_id, SUM(l.prix) AS ca, COUNT(DISTINCT l.order_id) AS nb_commandes
    FROM clean.lignes_commande l
    JOIN clean.commandes c ON c.order_id = l.order_id
    WHERE NOT c.est_annulee   -- même règle que Q1 à Q4
    GROUP BY l.seller_id
),
notes_vendeur AS (
    SELECT x.seller_id, ROUND(AVG(a.note), 2) AS note_moyenne
    FROM (SELECT DISTINCT seller_id, order_id FROM clean.lignes_commande) x
    JOIN clean.commandes c ON c.order_id = x.order_id
    JOIN clean.avis a      ON a.order_id = x.order_id
    WHERE NOT c.est_annulee   -- mêmes commandes que pour le CA
    GROUP BY x.seller_id
)
SELECT v.seller_id, v.ca, v.nb_commandes, n.note_moyenne,
       ROUND(100 * v.ca / SUM(v.ca) OVER (), 2) AS pct_ca_total
FROM ventes_vendeur v
LEFT JOIN notes_vendeur n ON n.seller_id = v.seller_id
ORDER BY v.ca DESC
LIMIT 10;
