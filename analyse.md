# Analyse de la performance commerciale d'Olist

Olist est une marketplace brésilienne qui met en relation des vendeurs indépendants et des clients. Ce document répond aux questions de la direction commerciale : comment faire croître le chiffre d'affaires de façon rentable et durable ?

Données : environ 99 000 commandes passées entre septembre 2016 et octobre 2018 ([dataset public Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce)), chargées dans PostgreSQL puis nettoyées (schémas `staging` puis `clean`).
Requêtes complètes : [`sql/03_analyse.sql`](sql/03_analyse.sql).

## Règles de calcul

| Indicateur | Définition |
|---|---|
| Chiffre d'affaires (CA) | Somme des prix des articles (`lignes_commande.prix`), frais de port exclus, hors commandes annulées ou indisponibles |
| Volume | Nombre de commandes distinctes |
| Panier moyen | CA / nombre de commandes |
| Période d'évolution | Janvier 2017 à août 2018 (les mois incomplets sont exclus) |
| Note client | 1 avis par commande (le plus récent), moyenne calculée par commande |
| Client mécontent | Note de 1 ou 2 sur 5 |
| Retard | Livraison après la date promise au client |

Pourquoi le CA est calculé sur les prix et pas sur les paiements : Les paiements incluent les intérêts des paiements en plusieurs fois et les bons d'achat : 250 commandes présentent un écart supérieur à 1 R$. Le prix des articles mesure la valeur réellement vendue.

## Synthèse

| # | Question | Réponse en une phrase |
|---|---|---|
| 1 | Le CA progresse-t-il ? | Oui : +138 % sur janvier-août 2018 par rapport à 2017, mais les ventes plafonnent depuis début 2018. |
| 2 | Quelles catégories comptent ? | 10 catégories font 62 % du CA ; `bed_bath_table`, n°1 en volume, est sous la moyenne en satisfaction. |
| 3 | Les clients reviennent-ils ? | Non : seulement 3 % des clients ont commandé deux fois ou plus. |
| 4 | Où perd-on en satisfaction ? | Dans les États où la promesse de livraison n'est pas tenue (RJ, BA, CE, MA, AL), pas forcément dans les plus éloignés. |
| 5 | Les retards font-ils baisser les notes ? | Oui, fortement : 62 % de clients mécontents en cas de retard, contre 9 % à l'heure. |
| 6 | Dépend-on de quelques vendeurs ? | Non : le top 10 pèse 13 % du CA, mais certains gros vendeurs sont mal notés. |

---

## Q1. Croissance : le CA progresse-t-il ?

Question métier : Le chiffre d'affaires est-il en croissance ? Cette croissance vient-elle du nombre de commandes ou du panier moyen ? Quels mois tirent les ventes ?

```sql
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
```

Résultats, janvier-août 2018 par rapport à janvier-août 2017

| Période | CA (R$) | Commandes | Panier moyen (R$) |
|---|---:|---:|---:|
| Janv.-août 2017 | 3 080 851 | 22 562 | 136,55 |
| Janv.-août 2018 | 7 341 037 | 53 530 | 137,14 |
| Évolution | +138 % | +137 % | +0,4 % |

Résultats mensuels

| Mois | CA (R$) | Commandes | Panier moyen (R$) |
|---|---:|---:|---:|
| 2017-01 | 120 098,27 | 787 | 152,60 |
| 2017-02 | 244 959,35 | 1 718 | 142,58 |
| 2017-03 | 368 341,32 | 2 617 | 140,75 |
| 2017-04 | 353 842,98 | 2 377 | 148,86 |
| 2017-05 | 503 159,19 | 3 640 | 138,23 |
| 2017-06 | 429 916,61 | 3 205 | 134,14 |
| 2017-07 | 492 287,30 | 3 946 | 124,76 |
| 2017-08 | 568 245,79 | 4 272 | 133,02 |
| 2017-09 | 621 415,91 | 4 227 | 147,01 |
| 2017-10 | 660 179,62 | 4 547 | 145,19 |
| 2017-11 | 1 003 862,14 | 7 421 | 135,27 |
| 2017-12 | 742 183,79 | 5 618 | 132,11 |
| 2018-01 | 945 456,29 | 7 187 | 131,55 |
| 2018-02 | 837 895,43 | 6 624 | 126,49 |
| 2018-03 | 981 051,06 | 7 168 | 136,87 |
| 2018-04 | 993 592,98 | 6 919 | 143,60 |
| 2018-05 | 992 871,75 | 6 833 | 145,31 |
| 2018-06 | 863 265,53 | 6 145 | 140,48 |
| 2018-07 | 878 044,27 | 6 233 | 140,87 |
| 2018-08 | 848 860,10 | 6 421 | 132,20 |

Insight : La croissance vient entièrement du volume : le nombre de commandes a plus que doublé, tandis que le panier moyen est resté stable autour de 125 à 150 R$. Le pic de novembre 2017 (Black Friday, 7 421 commandes, plus d'1 M R$) est le meilleur mois de la période. Mais depuis janvier 2018, les ventes plafonnent entre 6 000 et 7 200 commandes par mois.

Recommandation : La croissance peut maintenant venir de deux leviers : augmenter le panier moyen (ventes croisées, seuil de livraison gratuite) et faire revenir les clients existants (voir Q3). Il faut aussi préparer le Black Friday 2018 en priorité, en stock comme en capacité logistique.

---

## Q2. Produits : quelles catégories rapportent le plus, lesquelles déçoivent ?

Question métier : Sur quelles catégories repose le CA ? Certaines catégories importantes déçoivent-elles les clients ?

```sql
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
```

Résultats : les 10 premières catégories par CA

| Catégorie | CA (R$) | Commandes | Prix moyen (R$) | Part du CA (%) | Part cumulée (%) | Note |
|---|---:|---:|---:|---:|---:|---:|
| `health_beauty` | 1 255 695,13 | 8 800 | 130,34 | 9,3 | 9,3 | 4,19 |
| `watches_gifts` | 1 198 185,21 | 5 604 | 200,70 | 8,9 | 18,2 | 4,07 |
| `bed_bath_table` | 1 035 964,06 | 9 399 | 93,36 | 7,7 | 25,9 | 3,97 |
| `sports_leisure` | 979 740,92 | 7 673 | 114,06 | 7,3 | 33,1 | 4,18 |
| `computers_accessories` | 904 322,02 | 6 654 | 116,22 | 6,7 | 39,8 | 4,04 |
| `furniture_decor` | 727 465,05 | 6 425 | 87,67 | 5,4 | 45,2 | 4,02 |
| `housewares` | 626 825,80 | 5 847 | 90,65 | 4,6 | 49,9 | 4,16 |
| `cool_stuff` | 620 770,49 | 3 616 | 164,27 | 4,6 | 54,5 | 4,18 |
| `auto` | 586 585,73 | 3 872 | 139,53 | 4,3 | 58,8 | 4,10 |
| `garden_tools` | 481 009,94 | 3 505 | 111,14 | 3,6 | 62,4 | 4,14 |

Pour comparer : la note moyenne globale est de 4,12 (hors commandes annulées). La catégorie `office_furniture` (mobilier de bureau, 2 % du CA) a la plus faible note des catégories importantes : 3,62.

Insight : Le CA est concentré : le top 3 représente 25,9 % du CA et le top 10 environ 62 %. `bed_bath_table` (linge de maison) est la 1re catégorie en nombre de commandes (9 399), mais sa note (3,97) est sous la moyenne : c'est un gros volume de clients potentiellement déçus. `watches_gifts` combine un CA élevé et un panier haut de gamme (200 R$).

Recommandation : Lancer une revue qualité sur `bed_bath_table` et `office_furniture` (analyse des commentaires clients, fiabilité des vendeurs, délais de ces produits volumineux). Mettre en avant les catégories à la fois rentables et bien notées (`health_beauty`, `sports_leisure`, `cool_stuff`) dans les campagnes.

---

## Q3. Clients : nos clients reviennent-ils ?

Question métier : Quelle part des clients passe une deuxième commande ?

Attention : `customer_id` change à chaque commande. Le vrai client est identifié par `customer_unique_id`.

```sql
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
```

| Clients | Clients récurrents (2 commandes ou plus) | Taux de réachat |
|---:|---:|---:|
| 94 990 | 2 888 | 3,04 % |

Insight : 97 % des clients n'achètent qu'une seule fois. Toute la croissance repose donc sur l'acquisition de nouveaux clients, ce qui coûte cher et explique sans doute en partie le plafond vu en Q1.

Recommandation : Travailler la fidélisation : e-mail ou bon de réduction après la première livraison réussie, programme de fidélité. Passer de 3 % à 6 % de réachat représenterait environ 2 900 clients récurrents de plus sur la période étudiée, à coût d'acquisition quasi nul. Suivre ce taux comme KPI dans le tableau de bord.

---

## Q4. Géographie : où sont nos clients, où perd-on en satisfaction ?

Question métier : Où se concentrent les ventes ? Où les clients sont-ils le moins satisfaits, et pourquoi ?

```sql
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
```

Résultats : les 27 États

| État | Commandes | CA (R$) | Délai moyen (j) | Retard (%) | Frais de port / prix (%) | Note |
|---|---:|---:|---:|---:|---:|---:|
| SP | 41 125 | 5 163 867,22 | 8,7 | 4,5 | 13,8 | 4,21 |
| RJ | 12 697 | 1 811 623,42 | 15,2 | 12,1 | 16,8 | 3,90 |
| MG | 11 496 | 1 573 508,20 | 11,9 | 4,6 | 17,1 | 4,16 |
| RS | 5 415 | 742 559,78 | 15,2 | 6,1 | 18,1 | 4,15 |
| PR | 4 982 | 676 883,06 | 11,9 | 4,0 | 17,3 | 4,21 |
| SC | 3 599 | 518 578,28 | 14,9 | 8,2 | 17,2 | 4,10 |
| BA | 3 344 | 507 108,83 | 19,3 | 12,2 | 19,7 | 3,88 |
| DF | 2 120 | 300 886,45 | 12,9 | 5,7 | 16,8 | 4,09 |
| ES | 2 018 | 273 532,13 | 15,7 | 10,7 | 18,1 | 4,05 |
| GO | 1 998 | 287 870,46 | 15,5 | 6,5 | 18,3 | 4,07 |
| PE | 1 643 | 261 739,94 | 18,4 | 9,6 | 22,6 | 4,02 |
| CE | 1 323 | 226 264,06 | 21,2 | 13,8 | 21,3 | 3,88 |
| PA | 969 | 178 821,12 | 23,7 | 11,2 | 21,6 | 3,86 |
| MT | 902 | 156 313,53 | 18,0 | 6,0 | 19,0 | 4,11 |
| MA | 736 | 119 291,62 | 21,5 | 17,4 | 26,3 | 3,78 |
| MS | 708 | 116 754,65 | 15,5 | 9,7 | 16,4 | 4,14 |
| PB | 531 | 114 874,10 | 20,4 | 10,4 | 22,3 | 4,03 |
| PI | 490 | 86 660,09 | 19,4 | 13,9 | 24,4 | 3,93 |
| RN | 482 | 83 034,98 | 19,2 | 9,3 | 22,7 | 4,11 |
| AL | 411 | 80 314,81 | 24,5 | 21,4 | 19,8 | 3,76 |
| SE | 345 | 58 920,85 | 21,5 | 15,2 | 23,9 | 3,84 |
| TO | 278 | 49 407,99 | 17,6 | 9,9 | 23,7 | 4,11 |
| RO | 246 | 46 031,64 | 19,3 | 2,9 | 24,7 | 4,13 |
| AM | 147 | 22 356,84 | 26,4 | 2,8 | 24,5 | 4,22 |
| AC | 81 | 15 982,95 | 21,0 | 3,8 | 23,1 | 4,05 |
| AP | 68 | 13 474,30 | 27,2 | 3,0 | 20,7 | 4,19 |
| RR | 45 | 7 739,44 | 29,3 | 12,2 | 28,5 | 3,64 |

Insight :
- São Paulo (SP) pèse 41 % des commandes et 38 % du CA, avec la meilleure logistique (8,7 jours, 4,5 % de retard).
- Les États du Nord (AM, AP, AC, RO) sont livrés en 19 à 27 jours en moyenne, et pourtant leurs notes restent bonnes (4,05 à 4,22), car seulement environ 3 % des commandes arrivent en retard.
- À l'inverse, AL, MA, CE, BA et RJ ont 12 à 21 % de retards et des notes parmi les plus basses (3,76 à 3,90).
- Le client accepte un délai long s'il est annoncé. Ce qu'il sanctionne, c'est une date promise qui n'est pas tenue. Q5 le vérifie commande par commande.

Recommandation : Rio de Janeiro (RJ) est la priorité : 2e marché (1,8 M R$), mais 12 % de retards et une note de 3,90. Deux actions : fiabiliser les transporteurs sur cette zone, et calculer des dates de livraison promises plus réalistes dans le Nord-Est plutôt que des dates optimistes qui ne sont pas tenues.

---

## Q5. Expérience client : les retards font-ils baisser les notes ?

Question métier : Mesurer, commande par commande, l'effet d'un retard de livraison sur la satisfaction.

```sql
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
```

Résultats

| Livraison | Commandes | Note moyenne | Clients mécontents (note de 1 ou 2) |
|---|---:|---:|---:|
| À l'heure | 89 443 | 4,29 | 9,3 % |
| En retard | 6 381 | 2,27 | 62,4 % |

| Retard | Commandes | Note moyenne | Clients mécontents |
|---|---:|---:|---:|
| À l'heure | 89 443 | 4,29 | 9,3 % |
| 1 à 7 jours | 3 600 | 2,72 | 49,4 % |
| 8 à 14 jours | 1 446 | 1,67 | 80,2 % |
| Plus de 14 jours | 1 335 | 1,72 | 78,4 % |

Insight : En cas de retard, la note moyenne passe de 4,29 à 2,27 et la part de clients mécontents est 6,7 fois plus élevée. Au-delà de 7 jours de retard, environ 4 clients sur 5 sont mécontents. Ensuite, la note n'a plus beaucoup de marge pour baisser. Les retards ne concernent que 6,8 % des commandes livrées, mais elles concentrent environ un tiers des mauvais avis (32 %).

Recommandation : Suivre le taux de retard comme KPI logistique principal, suivi par vendeur et par État. Mettre en place une alerte : prévenir le client dès qu'un retard est probable et le dédommager (bon d'achat) au-delà de 7 jours, avant qu'il ne laisse un avis négatif.

---

## Q6. Vendeurs : quels vendeurs portent la plateforme, lesquels la pénalisent ?

Question métier : Le CA dépend-il de quelques gros vendeurs ? Ces vendeurs offrent-ils une bonne expérience client ?

```sql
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
```

Résultats : les 10 premiers vendeurs par CA (sur 3 053 vendeurs actifs)

| Vendeur | CA (R$) | Commandes | Note | Part du CA (%) |
|---|---:|---:|---:|---:|
| `4869f7a5...` | 229 237,63 | 1 131 | 4,14 | 1,70 |
| `53243585...` | 222 776,05 | 358 | 4,13 | 1,65 |
| `4a3ca931...` | 200 326,12 | 1 804 | 3,83 | 1,48 |
| `fa1c13f2...` | 192 842,13 | 584 | 4,34 | 1,43 |
| `7c67e144...` | 187 923,89 | 982 | 3,49 | 1,39 |
| `7e93a43e...` | 172 583,88 | 332 | 4,25 | 1,28 |
| `da8622b1...` | 160 236,57 | 1 314 | 4,18 | 1,19 |
| `7a67c85e...` | 141 715,54 | 1 159 | 4,25 | 1,05 |
| `1025f0e2...` | 138 968,55 | 915 | 3,99 | 1,03 |
| `955fee92...` | 135 159,70 | 1 286 | 4,16 | 1,00 |

Insight :
- Le CA est peu dépendant des gros vendeurs : le top 10 ne pèse que 13,2 % du CA, ce qui limite le risque si l'un d'eux quitte la plateforme.
- On voit deux modèles de vendeurs : des vendeurs "haut de gamme" (`53243585...` : 358 commandes, environ 620 R$ par commande) et des vendeurs "volume" (`4a3ca931...` : 1 804 commandes).
- Point de vigilance : `7c67e144...`, 5e vendeur en CA, a une note de 3,49, et `4a3ca931...` est à 3,83. Ensemble, ils représentent près de 2 800 commandes et donc beaucoup de clients exposés à une mauvaise expérience.

Recommandation : Mettre en place un suivi qualité des vendeurs (note, taux de retard, taux d'annulation) avec un plan d'accompagnement pour les gros vendeurs sous 4,0, en commençant par `7c67e144...`. À l'inverse, valoriser les vendeurs à la fois importants et bien notés (`fa1c13f2...`, 4,34) avec un badge ou une meilleure visibilité.

---

## Recommandations prioritaires pour la direction commerciale

1. Tenir la promesse de livraison (Q4, Q5) : c'est le premier facteur d'insatisfaction. Priorité à Rio de Janeiro et au Nord-Est, avec des dates promises réalistes et une alerte client en cas de retard.
2. Fidéliser (Q3) : avec 3 % de réachat, chaque point gagné apporte du CA sans coût d'acquisition. Action après la première livraison réussie.
3. Relancer la croissance par le panier (Q1) : les volumes plafonnent ; ventes croisées et seuil de livraison gratuite.
4. Piloter la qualité des vendeurs et des catégories (Q2, Q6) : accompagner les gros vendeurs et les catégories à fort volume mal notés (`bed_bath_table`, `office_furniture`, vendeur `7c67e144...`).

## Limites de l'analyse

- Les données couvrent 2016 à 2018 et ne contiennent ni coûts ni marges : on mesure le CA, pas la rentabilité.
- Le lien entre retard et note est une corrélation très forte, cohérente au niveau des commandes comme des États. Ce n'est pas une preuve expérimentale.
- Environ 0,8 % des commandes n'ont pas d'avis, et 158 codes postaux clients n'ont pas de coordonnées GPS.
