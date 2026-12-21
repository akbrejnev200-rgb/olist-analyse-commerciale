-- Inventaire exact de la base olist : nombre de lignes de chaque table
-- des schémas staging, clean et analytics.
-- (pg_stat_user_tables donne seulement une estimation, à 0 tant que
--  ANALYZE n'a pas tourné : c'est pour ça que la 1re version affichait 0.)
SELECT table_schema, table_name,
       (xpath('/row/n/text()',
              query_to_xml(format('SELECT COUNT(*) AS n FROM %I.%I', table_schema, table_name),
                           false, true, '')))[1]::text::bigint AS nb_lignes
FROM information_schema.tables
WHERE table_schema IN ('staging', 'clean', 'analytics')
  AND table_type = 'BASE TABLE'
ORDER BY table_schema, table_name;
