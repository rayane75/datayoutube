# ETAT - audit du run 00

Mesure le 2026-12-09, en lecture seule. Ce document sert de reference chiffree
aux runs 01 a 05 : chaque tableau est la sortie brute de la requete placee
juste dessous.

Conventions :
- Toutes les heures sont en **UTC** (`ts` de `snap`, noms de `data/raw/`).
- **Gel de l'audit** : derniere passe incluse `2026-12-09 01:04:13`
  (fichier `2026-12-09T01`). `data/raw/` etant en ajout seul, les requetes
  rendent les memes chiffres tant que ce gel est conserve.
- **30 derniers jours** = 2026-11-09 00:00 -> 2026-12-09 00:00 UTC, soit 30
  jours complets.
- `places` = lignes du chart (video x passe) ; `videos` = videos distinctes.

## 0. Reproduire

    cat prelude.sql requete.sql \
      | bin/db.sh -readonly -init /dev/null -markdown

- `-readonly` : `bin/db.sh` charge `sql/init.sql`, qui execute
  `CREATE OR REPLACE VIEW` dans `yt.duckdb`, ce qui est une ecriture. En lecture seule
  ce fichier echoue et le CLI s'arrete ; le second `-init /dev/null` le
  remplace. Les vues persistantes `s`, `ch` et `cat_ref` existent deja dans la base.
- `bin/db.sh` prend lui-meme `web/.export.lock` depuis le run 02 : ne pas
  l'entourer d'un `flock`, il s'attendrait lui-meme. C'est le verrou de `bin/export.sh`. Une connexion
  ouverte pendant l'ingestion la ferait echouer ; si l'export tourne, on attend.
- Controle : empreinte sha256 de `data/yt.duckdb` identique avant et apres
  l'audit, aucun fichier cree sous `data/`.

Prelude, a placer devant chaque requete :

```sql
SET temp_directory = '/tmp/yt-etat';  -- tout chemin hors de data/ (defaut : data/yt.duckdb.tmp)
SET memory_limit = '3GB';
SET threads = 6;
-- Gel de l'audit : derniere passe incluse = 2026-12-09T01 UTC.
CREATE TEMP VIEW sn AS
SELECT * FROM snap WHERE ts <= TIMESTAMP '2026-12-09 01:04:13';
-- Champs absents de snap (lang, duration_s, topics, tags) : lus dans le brut.
CREATE TEMP VIEW raw AS
SELECT * FROM read_json('data/raw/*.ndjson*', format = 'newline_delimited',
  columns = {ts: 'TIMESTAMP', region: 'VARCHAR', rank: 'BIGINT', id: 'VARCHAR',
             channel_id: 'VARCHAR', cat: 'VARCHAR', duration_s: 'BIGINT',
             lang: 'VARCHAR', topics: 'VARCHAR[]', tags: 'VARCHAR[]'})
WHERE ts <= TIMESTAMP '2026-12-09 01:04:13';
```

## 1. Schema

| table_name | table_type |
|------------|------------|
| cat_ref    | VIEW       |
| ch         | VIEW       |
| s          | VIEW       |
| snap       | BASE TABLE |

Colonnes de `snap` (12, sans aucun des champs riches) :

| column_name | data_type |
|-------------|-----------|
| src         | VARCHAR   |
| ts          | TIMESTAMP |
| region      | VARCHAR   |
| rank        | BIGINT    |
| id          | VARCHAR   |
| title       | VARCHAR   |
| channel_id  | VARCHAR   |
| channel     | VARCHAR   |
| cat         | VARCHAR   |
| published   | TIMESTAMP |
| views       | BIGINT    |
| likes       | BIGINT    |

|  premiere_passe  |  derniere_passe  | passes | regions | videos | lignes  |
|------------------|------------------|-------:|--------:|-------:|--------:|
| 2026-08-02 22:30 | 2026-12-09 01:04 | 2611   | 42      | 93303  | 4926708 |

Colonnes du NDJSON brut (dernier fichier). `lang`, `duration_s`, `topics`,
`tags`, `rr_blocked_here`, etc. n'existent que la, pas dans `snap` :

|   column_name   | column_type |
|-----------------|-------------|
| ts              | TIMESTAMP   |
| region          | VARCHAR     |
| rank            | BIGINT      |
| id              | VARCHAR     |
| title           | VARCHAR     |
| channel_id      | VARCHAR     |
| channel         | VARCHAR     |
| cat             | VARCHAR     |
| published       | TIMESTAMP   |
| views           | BIGINT      |
| likes           | BIGINT      |
| comments        | BIGINT      |
| duration_s      | BIGINT      |
| definition      | VARCHAR     |
| caption         | BOOLEAN     |
| licensed        | BOOLEAN     |
| lang            | VARCHAR     |
| topics          | VARCHAR[]   |
| tags            | VARCHAR[]   |
| license         | VARCHAR     |
| for_kids        | BOOLEAN     |
| was_live        | BOOLEAN     |
| live_start      | TIMESTAMP   |
| live_end        | TIMESTAMP   |
| rr_mode         | VARCHAR     |
| rr_blocked_here | VARCHAR[]   |

Le brut et `snap` ont le meme nombre de lignes, donc l'ingestion est complete :

| premiere_passe_champs_riches | lignes_brut |
|------------------------------|------------:|
| 2026-08-17 22:14             | 4926708     |

```sql
SELECT table_name, table_type FROM information_schema.tables
WHERE table_catalog = 'yt' ORDER BY 1;

SELECT column_name, data_type FROM information_schema.columns
WHERE table_catalog = 'yt' AND table_name = 'snap' ORDER BY ordinal_position;

SELECT strftime(min(ts), '%Y-%m-%d %H:%M') premiere_passe,
       strftime(max(ts), '%Y-%m-%d %H:%M') derniere_passe,
       count(DISTINCT ts) passes, count(DISTINCT region) regions,
       count(DISTINCT id) videos, count(*) lignes
FROM sn;

SELECT column_name, column_type
FROM (DESCRIBE SELECT * FROM read_json_auto('data/raw/2026-12-09T01.ndjson*'));

SELECT strftime(min(ts) FILTER (WHERE duration_s IS NOT NULL), '%Y-%m-%d %H:%M') premiere_passe_champs_riches,
       count(*) lignes_brut
FROM raw;
```

## 2. Completude

Une passe attendue par heure UTC. Douze regions collectent depuis le debut,
et trente depuis la passe du 2026-08-17 22h.

| region |    premiere    | presentes | attendues_debut | pct_debut | attendues_entree | pct_entree |
|--------|----------------|----------:|----------------:|----------:|-----------------:|-----------:|
| AR     | 2026-08-17 22h | 2256      | 3076            | 73.3      | 2716             | 83.1       |
| AT     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| CL     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| CO     | 2026-08-17 22h | 2256      | 3076            | 73.3      | 2716             | 83.1       |
| CZ     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| DK     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| EG     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| FI     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| GR     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| HU     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| ID     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| IE     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| KR     | 2026-08-17 22h | 2256      | 3076            | 73.3      | 2716             | 83.1       |
| MA     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| MX     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| NG     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| NL     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| NO     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| PH     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| PL     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| PT     | 2026-08-17 22h | 2256      | 3076            | 73.3      | 2716             | 83.1       |
| RO     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| SA     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| SE     | 2026-08-17 22h | 2256      | 3076            | 73.3      | 2716             | 83.1       |
| TH     | 2026-08-17 22h | 2256      | 3076            | 73.3      | 2716             | 83.1       |
| TR     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| TW     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| UA     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| VN     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| ZA     | 2026-08-17 22h | 2257      | 3076            | 73.4      | 2716             | 83.1       |
| FR     | 2026-08-02 22h | 2603      | 3076            | 84.6      | 3076             | 84.6       |
| BE     | 2026-08-02 22h | 2607      | 3076            | 84.8      | 3076             | 84.8       |
| CA     | 2026-08-02 22h | 2607      | 3076            | 84.8      | 3076             | 84.8       |
| CH     | 2026-08-02 22h | 2607      | 3076            | 84.8      | 3076             | 84.8       |
| DE     | 2026-08-02 22h | 2609      | 3076            | 84.8      | 3076             | 84.8       |
| ES     | 2026-08-02 22h | 2609      | 3076            | 84.8      | 3076             | 84.8       |
| GB     | 2026-08-02 22h | 2608      | 3076            | 84.8      | 3076             | 84.8       |
| IT     | 2026-08-02 22h | 2609      | 3076            | 84.8      | 3076             | 84.8       |
| JP     | 2026-08-02 22h | 2609      | 3076            | 84.8      | 3076             | 84.8       |
| US     | 2026-08-02 22h | 2607      | 3076            | 84.8      | 3076             | 84.8       |
| BR     | 2026-08-02 22h | 2610      | 3076            | 84.9      | 3076             | 84.9       |
| IN     | 2026-08-02 22h | 2610      | 3076            | 84.9      | 3076             | 84.9       |

Heures entierement manquantes, toutes regions, regroupees en trous :

| trous | heures_manquantes | pct  |
|------:|------------------:|-----:|
| 30    | 465               | 15.1 |

|     debut      |      fin       | heures |
|----------------|----------------|-------:|
| 2026-08-06 16h | 2026-08-06 16h | 1      |
| 2026-08-16 15h | 2026-08-16 20h | 6      |
| 2026-08-20 11h | 2026-08-20 11h | 1      |
| 2026-08-24 09h | 2026-08-24 18h | 10     |
| 2026-08-25 11h | 2026-08-27 22h | 60     |
| 2026-09-16 08h | 2026-09-16 18h | 11     |
| 2026-10-01 04h | 2026-10-01 04h | 1      |
| 2026-10-08 02h | 2026-10-08 02h | 1      |
| 2026-10-08 15h | 2026-10-08 23h | 9      |
| 2026-10-09 06h | 2026-10-11 18h | 61     |
| 2026-10-11 20h | 2026-10-13 17h | 46     |
| 2026-10-14 21h | 2026-10-15 16h | 20     |
| 2026-10-25 01h | 2026-10-25 01h | 1      |
| 2026-10-31 00h | 2026-10-31 00h | 1      |
| 2026-11-11 01h | 2026-11-11 10h | 10     |
| 2026-11-11 12h | 2026-11-11 12h | 1      |
| 2026-11-11 14h | 2026-11-11 14h | 1      |
| 2026-11-11 17h | 2026-11-11 21h | 5      |
| 2026-11-12 06h | 2026-11-12 23h | 18     |
| 2026-11-13 02h | 2026-11-13 10h | 9      |
| 2026-11-13 12h | 2026-11-13 23h | 12     |
| 2026-11-14 02h | 2026-11-19 09h | 128    |
| 2026-11-19 12h | 2026-11-19 18h | 7      |
| 2026-11-30 19h | 2026-11-30 20h | 2      |
| 2026-12-01 02h | 2026-12-01 02h | 1      |
| 2026-12-01 19h | 2026-12-01 21h | 3      |
| 2026-12-02 00h | 2026-12-02 20h | 21     |
| 2026-12-03 08h | 2026-12-03 16h | 9      |
| 2026-12-03 19h | 2026-12-03 19h | 1      |
| 2026-12-03 21h | 2026-12-04 04h | 8      |

Top 10 des plus longs trous :

|     debut      |      fin       | heures |
|----------------|----------------|-------:|
| 2026-11-14 02h | 2026-11-19 09h | 128    |
| 2026-10-09 06h | 2026-10-11 18h | 61     |
| 2026-08-25 11h | 2026-08-27 22h | 60     |
| 2026-10-11 20h | 2026-10-13 17h | 46     |
| 2026-12-02 00h | 2026-12-02 20h | 21     |
| 2026-10-14 21h | 2026-10-15 16h | 20     |
| 2026-11-12 06h | 2026-11-12 23h | 18     |
| 2026-11-13 12h | 2026-11-13 23h | 12     |
| 2026-09-16 08h | 2026-09-16 18h | 11     |
| 2026-08-24 09h | 2026-08-24 18h | 10     |

A noter : la passe `2026-12-03T20` est presente mais partielle. Le fichier de
`data/raw/` est une version reparee de 445 lignes, contre environ 2 100
normalement ; l'original corrompu est conserve dans `data/corrompu/`. Les
passes `2026-11-30T19` et `T20` (gzip de 0 octet) sont perdues.

```sql
-- 2a. Par region : passes presentes / attendues (une passe par heure UTC)
WITH g AS (SELECT min(date_trunc('hour', ts)) h0, max(date_trunc('hour', ts)) h1 FROM sn),
r AS (SELECT region, min(date_trunc('hour', ts)) r0,
             count(DISTINCT date_trunc('hour', ts)) presentes
      FROM sn GROUP BY region)
SELECT region, strftime(r0, '%Y-%m-%d %Hh') premiere, presentes,
       date_diff('hour', g.h0, g.h1) + 1 attendues_debut,
       round(100.0 * presentes / (date_diff('hour', g.h0, g.h1) + 1), 1) pct_debut,
       date_diff('hour', r0, g.h1) + 1 attendues_entree,
       round(100.0 * presentes / (date_diff('hour', r0, g.h1) + 1), 1) pct_entree
FROM r, g ORDER BY pct_entree, region;

-- 2b. Heures entierement manquantes (aucune region), regroupees en trous
CREATE TEMP TABLE trou AS
WITH h AS (SELECT DISTINCT date_trunc('hour', ts) hh FROM sn),
g AS (SELECT unnest(generate_series((SELECT min(hh) FROM h), (SELECT max(hh) FROM h),
                                    INTERVAL 1 HOUR)) hh),
m AS (SELECT hh FROM g ANTI JOIN h USING (hh)),
i AS (SELECT hh, hh - to_hours(row_number() OVER (ORDER BY hh)) grp FROM m)
SELECT min(hh) debut, max(hh) fin, count(*) heures FROM i GROUP BY grp;

SELECT count(*) trous, sum(heures) heures_manquantes,
       round(100.0 * sum(heures) / (SELECT date_diff('hour', min(ts), max(ts)) + 1 FROM sn), 1) pct
FROM trou;

SELECT strftime(debut, '%Y-%m-%d %Hh') debut, strftime(fin, '%Y-%m-%d %Hh') fin, heures
FROM trou ORDER BY trou.debut;

-- 2c. Top 10 des plus longs trous
SELECT strftime(debut, '%Y-%m-%d %Hh') debut, strftime(fin, '%Y-%m-%d %Hh') fin, heures
FROM trou ORDER BY heures DESC, trou.debut LIMIT 10;
```

## 3. Volume de nouvelles videos

`video_id` vus pour la premiere fois (toutes regions, sur tout l'historique),
par jour UTC :

|    jour    | nouvelles | passes |
|------------|----------:|-------:|
| 2026-11-09 | 805       | 24     |
| 2026-11-10 | 820       | 24     |
| 2026-11-11 | 733       | 7      |
| 2026-11-12 | 140       | 6      |
| 2026-11-13 | 894       | 3      |
| 2026-11-14 | 525       | 2      |
| 2026-11-15 | 0         | 0      |
| 2026-11-16 | 0         | 0      |
| 2026-11-17 | 0         | 0      |
| 2026-11-18 | 0         | 0      |
| 2026-11-19 | 1626      | 7      |
| 2026-11-20 | 1093      | 24     |
| 2026-11-21 | 771       | 24     |
| 2026-11-22 | 728       | 24     |
| 2026-11-23 | 830       | 24     |
| 2026-11-24 | 776       | 24     |
| 2026-11-25 | 798       | 24     |
| 2026-11-26 | 749       | 24     |
| 2026-11-27 | 915       | 24     |
| 2026-11-28 | 752       | 24     |
| 2026-11-29 | 781       | 24     |
| 2026-11-30 | 779       | 22     |
| 2026-12-01 | 801       | 20     |
| 2026-12-02 | 670       | 3      |
| 2026-12-03 | 614       | 11     |
| 2026-12-04 | 1004      | 19     |
| 2026-12-05 | 742       | 24     |
| 2026-12-06 | 771       | 24     |
| 2026-12-07 | 777       | 24     |
| 2026-12-08 | 806       | 24     |

|           jours            | n  | min | mediane | max  | moyenne |
|----------------------------|---:|----:|--------:|-----:|--------:|
| les 30 jours               | 30 | 0   | 773.5   | 1626 | 690.0   |
| jours complets (24 passes) | 16 | 728 | 779.0   | 1093 | 807.0   |

**Chiffre de dimensionnement du run 01 : environ 780 nouvelles videos par jour**
(mediane des jours complets : 779). Les pics de 1 626 (19/11) et 1 093
(20/11) sont du rattrapage : une video entree pendant le trou de 128 h est
« vue pour la premiere fois » a la reprise. Les jours a 0 sont ce trou-la.

```sql
-- Premiere observation de chaque video, toutes regions, sur tout l'historique.
-- Fenetre : les 30 derniers jours UTC complets (2026-11-09 -> 2026-12-08).
CREATE TEMP TABLE jour AS
WITH f AS (SELECT id, min(ts) t FROM sn GROUP BY id),
j AS (SELECT unnest(generate_series(DATE '2026-11-09', DATE '2026-12-08', INTERVAL 1 DAY))::DATE jour),
n AS (SELECT t::DATE jour, count(*) nouvelles FROM f GROUP BY 1),
p AS (SELECT ts::DATE jour, count(DISTINCT ts) passes FROM sn GROUP BY 1)
SELECT j.jour, coalesce(n.nouvelles, 0) nouvelles, coalesce(p.passes, 0) passes
FROM j LEFT JOIN n USING (jour) LEFT JOIN p USING (jour);

SELECT strftime(jour, '%Y-%m-%d') jour, nouvelles, passes FROM jour ORDER BY jour.jour;

SELECT 'les 30 jours' jours, count(*) n, min(nouvelles) min, median(nouvelles) mediane,
       max(nouvelles) max, round(avg(nouvelles)) moyenne FROM jour
UNION ALL
SELECT 'jours complets (24 passes)', count(*), min(nouvelles), median(nouvelles),
       max(nouvelles), round(avg(nouvelles)) FROM jour WHERE passes = 24;
```

## 4. Sorties de chart

Duree entre la premiere et la derniere observation, toutes regions
confondues, pour les videos entrees plus de 7 jours avant la fin de l'audit.
Les videos vues dans les 24 premieres heures de collecte sont exclues, car
elles etaient deja au chart avant le debut.

|      tranche       | videos | pct  | pct_cumule |
|--------------------|-------:|-----:|-----------:|
| a. une seule passe | 4400   | 5.1  | 5.1        |
| b. < 12 h          | 21397  | 24.6 | 29.6       |
| c. 12-24 h         | 21968  | 25.2 | 54.9       |
| d. 1-2 j           | 19940  | 22.9 | 77.8       |
| e. 2-3 j           | 7554   | 8.7  | 86.5       |
| f. 3-7 j           | 8618   | 9.9  | 96.4       |
| g. >= 7 j          | 3139   | 3.6  | 100.0      |

|      population       | videos | p25_h | mediane_h | p75_h | p90_h | pct_sortie_avant_7j |
|-----------------------|-------:|------:|----------:|------:|------:|--------------------:|
| toutes                | 87016  | 9.0   | 22.0      | 44.1  | 91.0  | 96.4                |
| fenetre 7 j sans trou | 28019  | 11.0  | 23.0      | 46.0  | 94.1  | 96.0                |

**96,4 % des videos sortent de tous les charts avant 7 jours ; la duree
mediane au chart est de 22 h.** La seconde ligne ne garde que les videos dont
la fenetre de 7 jours ne contient aucune heure manquante. Le chiffre ne bouge
presque pas (96,0 %) : les trous ne l'expliquent pas. Le biais du survivant
est donc quasi total : sans suivi hors chart, la trajectoire de 96 % des
videos s'arrete a leur sortie.

```sql
-- Duree entre premiere et derniere observation, toutes regions confondues.
-- Videos entrees il y a plus de 7 jours (avant fin - 7 j). Exclues : celles vues
-- dans les 24 premieres heures de collecte (deja au chart avant le debut).
CREATE TEMP TABLE vie AS
WITH v AS (SELECT id, min(ts) e, max(ts) x FROM sn GROUP BY id),
b AS (SELECT min(ts) t0, max(ts) t1 FROM sn)
SELECT id, e, x, (epoch(x) - epoch(e)) / 3600.0 h
FROM v, b
WHERE e <= b.t1 - INTERVAL 7 DAY AND e > b.t0 + INTERVAL 24 HOUR;

-- Trous de collecte complets (cf. point 2), pour la variante robuste.
CREATE TEMP TABLE manque AS
WITH h AS (SELECT DISTINCT date_trunc('hour', ts) hh FROM sn),
g AS (SELECT unnest(generate_series((SELECT min(hh) FROM h), (SELECT max(hh) FROM h),
                                    INTERVAL 1 HOUR)) hh)
SELECT hh FROM g ANTI JOIN h USING (hh);

SELECT CASE WHEN h = 0 THEN 'a. une seule passe'
            WHEN h < 12 THEN 'b. < 12 h'
            WHEN h < 24 THEN 'c. 12-24 h'
            WHEN h < 48 THEN 'd. 1-2 j'
            WHEN h < 72 THEN 'e. 2-3 j'
            WHEN h < 168 THEN 'f. 3-7 j'
            ELSE 'g. >= 7 j' END tranche,
       count(*) videos,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1) pct,
       round(100.0 * sum(count(*)) OVER (ORDER BY tranche) / sum(count(*)) OVER (), 1) pct_cumule
FROM vie GROUP BY 1 ORDER BY 1;

SELECT 'toutes' population, count(*) videos,
       round(quantile_cont(h, 0.25), 1) p25_h, round(median(h), 1) mediane_h,
       round(quantile_cont(h, 0.75), 1) p75_h, round(quantile_cont(h, 0.90), 1) p90_h,
       round(100.0 * count(*) FILTER (WHERE h < 168) / count(*), 1) pct_sortie_avant_7j
FROM vie
UNION ALL
-- Variante robuste : aucune heure manquante dans [entree, entree + 7 j].
SELECT 'fenetre 7 j sans trou', count(*),
       round(quantile_cont(h, 0.25), 1), round(median(h), 1),
       round(quantile_cont(h, 0.75), 1), round(quantile_cont(h, 0.90), 1),
       round(100.0 * count(*) FILTER (WHERE h < 168) / count(*), 1)
FROM vie
WHERE NOT EXISTS (SELECT 1 FROM manque m
                  WHERE m.hh BETWEEN date_trunc('hour', vie.e) AND vie.e + INTERVAL 7 DAY);
```

## 5. Cout estime du suivi 7 jours

Simulation sur les vraies dates de premiere observation, avec la cadence
degressive demandee. Elle donne 48 releves par video :
- de +1 a +24 h, toutes les heures (24 releves) ;
- de +27 a +72 h, toutes les 3 h (16 releves) ;
- de +84 a +168 h, toutes les 12 h (8 releves).

Les ids dus a la meme heure sont groupes par 50, et un appel `videos.list`
coute 1 u : `cout(h) = ceil(ids_dus(h) / 50)`.

`u_hors_chart` est une variante : on saute le releve si la video est dans une
passe de chart a cette heure-la, puisque `collect.sh` renvoie deja ses
statistiques.

| releves_par_video |
|------------------:|
| 48                |

|    jour    | releves | u_naif | u_hors_chart | passes_du_jour | passes_8j |
|------------|--------:|-------:|-------------:|---------------:|----------:|
| 2026-11-09 | 40795   | 825    | 478          | 24             | 192       |
| 2026-11-10 | 40374   | 820    | 471          | 24             | 192       |
| 2026-11-11 | 37846   | 770    | 678          | 7              | 175       |
| 2026-11-12 | 34878   | 710    | 623          | 6              | 157       |
| 2026-11-13 | 36146   | 732    | 703          | 3              | 136       |
| 2026-11-14 | 33416   | 681    | 659          | 2              | 114       |
| 2026-11-15 | 17976   | 370    | 370          | 0              | 90        |
| 2026-11-16 | 11484   | 242    | 242          | 0              | 66        |
| 2026-11-17 | 6002    | 132    | 132          | 0              | 42        |
| 2026-11-18 | 4354    | 95     | 95           | 0              | 18        |
| 2026-11-19 | 20209   | 416    | 287          | 7              | 18        |
| 2026-11-20 | 41234   | 838    | 360          | 24             | 36        |
| 2026-11-21 | 38158   | 774    | 384          | 24             | 57        |
| 2026-11-22 | 37930   | 770    | 409          | 24             | 79        |
| 2026-11-23 | 34670   | 706    | 377          | 24             | 103       |
| 2026-11-24 | 37967   | 770    | 439          | 24             | 127       |
| 2026-11-25 | 38541   | 784    | 455          | 24             | 151       |
| 2026-11-26 | 39086   | 791    | 454          | 24             | 175       |
| 2026-11-27 | 38900   | 788    | 439          | 24             | 192       |
| 2026-11-28 | 39356   | 798    | 436          | 24             | 192       |
| 2026-11-29 | 38126   | 774    | 435          | 24             | 192       |
| 2026-11-30 | 37285   | 761    | 450          | 22             | 190       |
| 2026-12-01 | 37431   | 761    | 485          | 20             | 186       |
| 2026-12-02 | 32243   | 658    | 625          | 3              | 165       |
| 2026-12-03 | 37947   | 768    | 611          | 11             | 152       |
| 2026-12-04 | 37273   | 756    | 473          | 19             | 147       |
| 2026-12-05 | 40479   | 819    | 462          | 24             | 147       |
| 2026-12-06 | 37384   | 758    | 421          | 24             | 147       |
| 2026-12-07 | 36996   | 753    | 414          | 24             | 147       |
| 2026-12-08 | 37496   | 761    | 422          | 24             | 149       |

|         jours         | n  | med_naif | pire_naif | med_hors_chart | pire_hors_chart |
|-----------------------|---:|---------:|----------:|---------------:|----------------:|
| les 30 jours          | 30 | 761.0    | 838       | 439.0          | 703             |
| arriere 8 j sans trou | 5  | 798.0    | 825       | 439.0          | 478             |

| pire_jour_naif | u_naif | u_hors_chart |
|----------------|-------:|-------------:|
| 2026-11-20     | 838    | 360          |

**Cout median : 761 u/j. Pire jour : 838 u/j (20/11, rattrapage apres le
trou).** Controle croise : 779 nouvelles/j x 48 / 50 = 748 u/j ; l'ecart vient
de l'arrondi `ceil` par heure. Sur les seuls jours ou les 8 jours precedents
sont sans trou, la mediane est de 798 u/j. Majorant : meme 1 626 entrees par
jour pendant 7 jours (le pic de rattrapage) ne couteraient que ~1 600 u/j
(1 626 x 48 / 50 = 1 561, plus au plus 24 u d'arrondi horaire).

```sql
-- Simulation sur les vraies premieres observations. Par video, 48 releves :
-- +1..+24 h chaque heure (24), +27..+72 h toutes les 3 h (16), +84..+168 h
-- toutes les 12 h (8). Un appel = 50 ids = 1 u ; les ids dus a la meme heure
-- sont groupes : cout(h) = ceil(ids_dus(h) / 50).
-- Variante B : un releve est inutile si la video figure dans une passe de chart
-- a cette heure-la (collect.sh renvoie deja ses statistiques).
CREATE TEMP TABLE tick AS
WITH f AS (SELECT id, date_trunc('hour', min(ts)) h0 FROM sn GROUP BY id),
k AS (SELECT unnest(list_concat(range(1, 25), range(27, 73, 3), range(84, 169, 12))) k)
SELECT f.id, f.h0 + to_hours(k.k) h FROM f, k;

CREATE TEMP TABLE vu AS SELECT DISTINCT id, date_trunc('hour', ts) h FROM sn;

CREATE TEMP TABLE cout AS
WITH a AS (SELECT h, count(*) n FROM tick GROUP BY h),
b AS (SELECT h, count(*) n FROM (SELECT * FROM tick ANTI JOIN vu USING (id, h)) GROUP BY h),
p AS (SELECT ts::DATE jour, count(DISTINCT ts) passes FROM sn GROUP BY 1)
SELECT a.h::DATE jour, sum(a.n) releves, sum(ceil(a.n / 50.0))::INT u_naif,
       sum(ceil(coalesce(b.n, 0) / 50.0))::INT u_hors_chart
FROM a LEFT JOIN b USING (h)
WHERE a.h::DATE BETWEEN DATE '2026-11-09' AND DATE '2026-12-08'
GROUP BY 1;

SELECT (SELECT count(*) FROM range(1, 25)) + (SELECT count(*) FROM range(27, 73, 3))
     + (SELECT count(*) FROM range(84, 169, 12)) releves_par_video;

SELECT strftime(c.jour, '%Y-%m-%d') jour, c.releves, c.u_naif, c.u_hors_chart,
       coalesce(p.passes, 0) passes_du_jour,
       (SELECT count(*) FROM (SELECT DISTINCT date_trunc('hour', ts) FROM sn
         WHERE ts >= c.jour - INTERVAL 7 DAY AND ts < c.jour + INTERVAL 1 DAY)) passes_8j
FROM cout c LEFT JOIN (SELECT ts::DATE jour, count(DISTINCT ts) passes FROM sn GROUP BY 1) p
  ON p.jour = c.jour
ORDER BY c.jour;

SELECT 'les 30 jours' jours, count(*) n,
       median(u_naif) med_naif, max(u_naif) pire_naif,
       median(u_hors_chart) med_hors_chart, max(u_hors_chart) pire_hors_chart
FROM cout
UNION ALL
-- Jours dont les 8 jours [J-7, J] n'ont aucun trou : arriere complet.
SELECT 'arriere 8 j sans trou', count(*), median(u_naif), max(u_naif),
       median(u_hors_chart), max(u_hors_chart)
FROM cout c
WHERE (SELECT count(DISTINCT date_trunc('hour', ts)) FROM sn
       WHERE ts >= c.jour - INTERVAL 7 DAY AND ts < c.jour + INTERVAL 1 DAY) = 192;

SELECT strftime(jour, '%Y-%m-%d') pire_jour_naif, u_naif, u_hors_chart
FROM cout ORDER BY u_naif DESC LIMIT 1;
```

## 6. Composition

### 6a. Gaming / Musique / autres et Shorts, par region (30 derniers jours)

Categories : `20` = Gaming, `10` = Musique. `_pl` = part des places,
`_vid` = part des videos distinctes. Shorts : `duration_s <= 180`.

| region | videos | gaming_pl | music_pl | autres_pl | gaming_vid | music_vid | autres_vid | shorts_pl | shorts_vid |
|--------|-------:|----------:|---------:|----------:|-----------:|----------:|-----------:|----------:|-----------:|
| AR     | 1411   | 38.7      | 39.3     | 22.0      | 43.7       | 33.4      | 23.0       | 22.8      | 22.9       |
| AT     | 909    | 35.1      | 37.1     | 27.8      | 65.1       | 12.5      | 22.3       | 35.0      | 14.3       |
| BE     | 348    | 33.4      | 40.8     | 25.7      | 52.9       | 21.8      | 25.3       | 30.4      | 25.6       |
| BR     | 1796   | 30.8      | 37.2     | 32.0      | 37.6       | 32.3      | 30.1       | 21.1      | 17.8       |
| CA     | 1463   | 31.7      | 35.3     | 33.0      | 40.3       | 28.0      | 31.7       | 28.3      | 25.4       |
| CH     | 323    | 31.2      | 34.5     | 34.2      | 48.0       | 19.5      | 32.5       | 41.6      | 30.0       |
| CL     | 1321   | 36.6      | 34.7     | 28.7      | 46.6       | 29.8      | 23.7       | 22.2      | 17.6       |
| CO     | 1382   | 38.0      | 35.7     | 26.3      | 42.5       | 33.4      | 24.1       | 18.1      | 15.8       |
| CZ     | 335    | 35.2      | 39.9     | 24.9      | 52.2       | 24.8      | 23.0       | 25.8      | 26.0       |
| DE     | 1402   | 35.7      | 35.9     | 28.4      | 43.2       | 30.2      | 26.6       | 32.6      | 26.7       |
| DK     | 321    | 42.3      | 30.3     | 27.4      | 66.0       | 11.8      | 22.1       | 30.5      | 24.0       |
| EG     | 992    | 39.1      | 41.5     | 19.3      | 53.1       | 29.6      | 17.2       | 21.3      | 13.4       |
| ES     | 912    | 37.0      | 37.4     | 25.6      | 45.1       | 29.6      | 25.3       | 22.8      | 23.8       |
| FI     | 303    | 38.9      | 39.4     | 21.7      | 60.4       | 20.1      | 19.5       | 35.9      | 26.1       |
| FR     | 1291   | 35.4      | 36.1     | 28.5      | 43.2       | 30.7      | 26.1       | 31.5      | 29.7       |
| GB     | 1701   | 34.7      | 34.1     | 31.2      | 44.3       | 26.8      | 28.9       | 28.0      | 24.5       |
| GR     | 310    | 34.9      | 32.2     | 33.0      | 50.3       | 21.6      | 28.1       | 33.0      | 29.0       |
| HU     | 328    | 39.6      | 41.6     | 18.8      | 54.0       | 27.1      | 18.9       | 28.8      | 28.7       |
| ID     | 1298   | 42.1      | 40.7     | 17.2      | 58.5       | 27.1      | 14.4       | 8.5       | 7.2        |
| IE     | 303    | 27.5      | 35.1     | 37.4      | 41.6       | 20.8      | 37.6       | 35.8      | 34.0       |
| IN     | 1064   | 28.2      | 38.6     | 33.2      | 42.7       | 30.0      | 27.3       | 26.5      | 18.6       |
| IT     | 769    | 36.2      | 34.8     | 29.0      | 48.9       | 28.3      | 22.8       | 28.8      | 24.7       |
| JP     | 1574   | 45.7      | 35.2     | 19.1      | 55.9       | 25.6      | 18.5       | 14.4      | 10.6       |
| KR     | 935    | 44.2      | 43.1     | 12.7      | 59.0       | 29.4      | 11.6       | 20.5      | 14.9       |
| MA     | 964    | 39.9      | 45.1     | 15.0      | 54.6       | 29.4      | 16.1       | 16.3      | 10.9       |
| MX     | 1659   | 35.2      | 37.3     | 27.5      | 35.8       | 40.0      | 24.2       | 21.1      | 17.8       |
| NG     | 342    | 26.8      | 31.8     | 41.5      | 40.9       | 22.8      | 36.3       | 54.7      | 39.5       |
| NL     | 409    | 35.6      | 36.5     | 27.8      | 47.9       | 24.9      | 27.1       | 32.4      | 30.6       |
| NO     | 303    | 41.9      | 35.1     | 23.0      | 64.4       | 11.6      | 24.1       | 27.9      | 22.1       |
| PH     | 455    | 35.2      | 35.5     | 29.3      | 42.9       | 29.0      | 28.1       | 9.7       | 11.4       |
| PL     | 576    | 41.2      | 43.3     | 15.5      | 57.1       | 26.9      | 16.0       | 30.4      | 22.0       |
| PT     | 345    | 34.1      | 40.5     | 25.4      | 47.2       | 24.3      | 28.4       | 23.1      | 21.2       |
| RO     | 372    | 39.5      | 48.6     | 11.9      | 60.8       | 30.1      | 9.1        | 17.3      | 14.8       |
| SA     | 1002   | 27.6      | 39.4     | 33.0      | 36.2       | 34.5      | 29.2       | 21.8      | 17.3       |
| SE     | 391    | 39.5      | 34.4     | 26.1      | 56.0       | 16.4      | 27.6       | 23.9      | 23.3       |
| TH     | 926    | 42.8      | 39.4     | 17.8      | 56.2       | 28.7      | 15.1       | 13.4      | 12.5       |
| TR     | 734    | 41.8      | 44.6     | 13.6      | 56.8       | 31.2      | 12.0       | 25.9      | 18.9       |
| TW     | 602    | 39.0      | 41.1     | 19.9      | 52.2       | 30.1      | 17.8       | 14.2      | 13.3       |
| UA     | 521    | 42.2      | 46.5     | 11.4      | 54.7       | 34.5      | 10.7       | 26.1      | 20.0       |
| US     | 1385   | 32.5      | 35.0     | 32.5      | 41.2       | 27.3      | 31.5       | 26.7      | 24.6       |
| VN     | 386    | 39.8      | 38.7     | 21.5      | 51.0       | 29.3      | 19.7       | 3.0       | 1.8        |
| ZA     | 372    | 39.0      | 43.1     | 17.9      | 54.6       | 26.9      | 18.5       | 6.4       | 8.3        |

|   perimetre    | gaming_pl | music_pl | autres_pl | shorts_pl | duree_nulle_pl |
|----------------|----------:|---------:|----------:|----------:|---------------:|
| toutes regions | 36.8      | 38.3     | 24.9      | 24.7      | 0.0            |

Le seuil de 180 s ne detecte pas les Shorts : parmi les videos de 180 s ou
moins, 62,3 % sont de la Musique (des clips de 2 a 3 minutes), et seules
9,3 % durent 60 s ou moins.

| pct_musique_parmi_le_180s | pct_le_60s_parmi_le_180s |
|--------------------------:|-------------------------:|
| 62.3                      | 9.3                      |

```sql
-- 6a. Par region, 30 derniers jours (2026-11-09 00:00 -> 2026-12-09 00:00 UTC).
-- places = lignes du chart (video x passe) ; videos = video distinctes du pays.
-- Shorts : duration_s <= 180 (champ present sur toute la fenetre).
CREATE TEMP TABLE w AS
SELECT region, ts, id, cat, duration_s FROM raw
WHERE ts >= TIMESTAMP '2026-11-09' AND ts < TIMESTAMP '2026-12-09';

CREATE TEMP TABLE wv AS
SELECT region, id, arg_max(cat, ts) cat, arg_max(duration_s, ts) d FROM w GROUP BY 1, 2;

WITH pl AS (
  SELECT region,
         round(100.0 * count(*) FILTER (WHERE cat = '20') / count(*), 1) gaming_pl,
         round(100.0 * count(*) FILTER (WHERE cat = '10') / count(*), 1) music_pl,
         round(100.0 * count(*) FILTER (WHERE cat NOT IN ('10', '20')) / count(*), 1) autres_pl,
         round(100.0 * count(*) FILTER (WHERE duration_s <= 180) / count(*), 1) shorts_pl
  FROM w GROUP BY region),
vd AS (
  SELECT region, count(*) videos,
         round(100.0 * count(*) FILTER (WHERE cat = '20') / count(*), 1) gaming_vid,
         round(100.0 * count(*) FILTER (WHERE cat = '10') / count(*), 1) music_vid,
         round(100.0 * count(*) FILTER (WHERE cat NOT IN ('10', '20')) / count(*), 1) autres_vid,
         round(100.0 * count(*) FILTER (WHERE d <= 180) / count(*), 1) shorts_vid
  FROM wv GROUP BY region)
SELECT region, videos, gaming_pl, music_pl, autres_pl, gaming_vid, music_vid, autres_vid,
       shorts_pl, shorts_vid
FROM pl JOIN vd USING (region) ORDER BY region;

SELECT 'toutes regions' perimetre,
       round(100.0 * count(*) FILTER (WHERE cat = '20') / count(*), 1) gaming_pl,
       round(100.0 * count(*) FILTER (WHERE cat = '10') / count(*), 1) music_pl,
       round(100.0 * count(*) FILTER (WHERE cat NOT IN ('10', '20')) / count(*), 1) autres_pl,
       round(100.0 * count(*) FILTER (WHERE duration_s <= 180) / count(*), 1) shorts_pl,
       round(100.0 * count(*) FILTER (WHERE duration_s IS NULL) / count(*), 2) duree_nulle_pl
FROM w;

-- Shorts : part des <= 180 s qui sont de la Musique (un clip de 2:50 n'est pas un Short).
SELECT round(100.0 * count(*) FILTER (WHERE cat = '10') / count(*), 1) pct_musique_parmi_le_180s,
       round(100.0 * count(*) FILTER (WHERE d <= 60) / count(*), 1) pct_le_60s_parmi_le_180s
FROM (SELECT id, arg_max(cat, ts) cat, arg_max(duration_s, ts) d FROM w GROUP BY id)
WHERE d <= 180;
```

### 6b. Taux « Non identifie » de la taxonomie jeu/artiste

Calcule par une copie conforme des etapes 1 a 4 de `bin/export-tree.sh`. Sur
tout l'historique, les chiffres concordent exactement avec la couverture
publiee par le dashboard (`web/data/tree/index.json`, meme gel) : 6 473 et
15 557.

| categorie |      periode      | videos | non_identifie | pct  |
|-----------|-------------------|-------:|--------------:|-----:|
| Gaming    | tout l'historique | 51161  | 15557         | 30.4 |
| Gaming    | 30 derniers jours | 11364  | 3470          | 30.5 |
| Musique   | tout l'historique | 28003  | 6473          | 23.1 |
| Musique   | 30 derniers jours | 6978   | 1592          | 22.8 |

Detail par source de rattachement (30 derniers jours) :

| categorie |        src         | videos | pct  |
|-----------|--------------------|-------:|-----:|
| Gaming    | titre              | 5985   | 52.7 |
| Gaming    | aucun              | 3470   | 30.5 |
| Gaming    | chaine             | 993    | 8.7  |
| Gaming    | inference          | 916    | 8.1  |
| Musique   | artiste-sans-genre | 5075   | 72.7 |
| Musique   | aucun              | 1592   | 22.8 |
| Musique   | artiste            | 311    | 4.5  |

France seule (30 derniers jours) :

| categorie | videos_fr | pct_non_identifie |
|-----------|----------:|------------------:|
| Gaming    | 583       | 20.8              |
| Musique   | 397       | 13.6              |

```sql
-- Rattachement jeu/artiste : copie conforme des etapes 1 a 4 de bin/export-tree.sh,
-- sur sn au lieu de snap (meme table, gelee a la fin de l'audit).
CREATE TEMP TABLE dv AS
SELECT id, arg_max(cat, ts) cat, arg_max(title, ts) titre, arg_max(channel, ts) chaine,
       arg_max(channel_id, ts) chaine_id
FROM sn GROUP BY id;
CREATE TEMP TABLE lex_jeu AS SELECT * FROM read_csv('etc/taxonomy/jeux.tsv', delim='\t', header=true,
  columns={'jeu':'VARCHAR','genre':'VARCHAR','alias':'VARCHAR'});
CREATE TEMP TABLE lex_chaine AS SELECT * FROM read_csv('etc/taxonomy/jeux_chaines.tsv', delim='\t', header=true,
  columns={'chaine':'VARCHAR','jeu':'VARCHAR','genre':'VARCHAR'});
CREATE TEMP TABLE lex_artiste AS SELECT * FROM read_csv('etc/taxonomy/artistes.tsv', delim='\t', header=true,
  columns={'artiste':'VARCHAR','genre':'VARCHAR'});
CREATE TEMP TABLE jeu_titre AS
SELECT id, jeu, genre FROM (
  SELECT d.id, l.jeu, l.genre,
         row_number() OVER (PARTITION BY d.id ORDER BY length(l.alias) DESC, l.jeu) rn
  FROM (SELECT id, lower(titre) t FROM dv WHERE cat = '20') d
  JOIN lex_jeu l ON position(l.alias IN d.t) > 0
) WHERE rn = 1;
CREATE TEMP TABLE jeu_infere AS
WITH c AS (
  SELECT d.chaine_id, j.jeu, j.genre, count(*) n
  FROM dv d JOIN jeu_titre j USING (id) WHERE d.cat = '20' GROUP BY 1, 2, 3),
t AS (SELECT chaine_id, sum(n) tot FROM c GROUP BY 1)
SELECT c.chaine_id, c.jeu, c.genre FROM c JOIN t USING (chaine_id)
WHERE c.n >= 3 AND c.n::DOUBLE / t.tot >= 0.6
QUALIFY row_number() OVER (PARTITION BY c.chaine_id ORDER BY c.n DESC) = 1;
CREATE TEMP TABLE artiste_vid AS
SELECT id, nullif(trim(a), '') artiste FROM (
  SELECT id, CASE
    WHEN chaine LIKE '%- Topic' THEN regexp_replace(chaine, ' - Topic$', '')
    WHEN lower(chaine) LIKE '%vevo' THEN regexp_replace(chaine, '(?i)vevo$', '')
    WHEN regexp_matches(titre, '^[^-]{2,40} - ') THEN regexp_extract(titre, '^([^-]{2,40}) - ', 1)
    END a
  FROM dv WHERE cat = '10');
CREATE TEMP TABLE tax AS
SELECT d.id, d.cat,
  CASE d.cat
    WHEN '20' THEN CASE WHEN jt.id IS NOT NULL THEN 'titre'
                        WHEN lc.chaine IS NOT NULL THEN 'chaine'
                        WHEN ji.chaine_id IS NOT NULL THEN 'inference'
                        ELSE 'aucun' END
    WHEN '10' THEN CASE WHEN la.genre IS NOT NULL THEN 'artiste'
                        WHEN av.artiste IS NOT NULL THEN 'artiste-sans-genre'
                        ELSE 'aucun' END
  END src
FROM dv d
LEFT JOIN jeu_titre jt ON jt.id = d.id
LEFT JOIN lex_chaine lc ON lc.chaine = d.chaine
LEFT JOIN jeu_infere ji ON ji.chaine_id = d.chaine_id
LEFT JOIN artiste_vid av ON av.id = d.id
LEFT JOIN lex_artiste la ON la.artiste = av.artiste
WHERE d.cat IN ('10', '20');

-- « Non identifie » = src 'aucun' (meme definition que la couverture du dashboard).
WITH r AS (SELECT DISTINCT id FROM sn
           WHERE ts >= TIMESTAMP '2026-11-09' AND ts < TIMESTAMP '2026-12-09')
SELECT CASE cat WHEN '20' THEN 'Gaming' ELSE 'Musique' END categorie,
       'tout l''historique' periode, count(*) videos,
       count(*) FILTER (WHERE src = 'aucun') non_identifie,
       round(100.0 * count(*) FILTER (WHERE src = 'aucun') / count(*), 1) pct
FROM tax GROUP BY cat
UNION ALL
SELECT CASE cat WHEN '20' THEN 'Gaming' ELSE 'Musique' END, '30 derniers jours', count(*),
       count(*) FILTER (WHERE src = 'aucun'),
       round(100.0 * count(*) FILTER (WHERE src = 'aucun') / count(*), 1)
FROM tax SEMI JOIN r USING (id) GROUP BY cat
ORDER BY 1, 2 DESC;

-- Detail par source de rattachement, 30 derniers jours.
WITH r AS (SELECT DISTINCT id FROM sn
           WHERE ts >= TIMESTAMP '2026-11-09' AND ts < TIMESTAMP '2026-12-09')
SELECT CASE cat WHEN '20' THEN 'Gaming' ELSE 'Musique' END categorie, src, count(*) videos,
       round(100.0 * count(*) / sum(count(*)) OVER (PARTITION BY cat), 1) pct
FROM tax SEMI JOIN r USING (id) GROUP BY cat, src ORDER BY 1, 3 DESC;

-- France seule, 30 derniers jours.
WITH r AS (SELECT DISTINCT id FROM sn WHERE region = 'FR'
           AND ts >= TIMESTAMP '2026-11-09' AND ts < TIMESTAMP '2026-12-09')
SELECT CASE cat WHEN '20' THEN 'Gaming' ELSE 'Musique' END categorie, count(*) videos_fr,
       round(100.0 * count(*) FILTER (WHERE src = 'aucun') / count(*), 1) pct_non_identifie
FROM tax SEMI JOIN r USING (id) GROUP BY cat ORDER BY 1;
```

## 7. Remplissage

### 7a-7b. `lang`, `duration_s`, `topics`, `tags` depuis la passe du 2026-08-17 22h

|          base          |    n    | lang_null | duree_null | topics_vides | tags_vides |
|------------------------|--------:|----------:|-----------:|-------------:|-----------:|
| lignes (video x passe) | 4716251 | 0.0       | 0.0        | 1.8          | 19.8       |
| videos distinctes      | 87481   | 0.0       | 0.0        | 2.0          | 21.6       |

|  mois   | videos | lang_null |
|---------|-------:|----------:|
| 2026-08 | 11768  | 0.0       |
| 2026-09 | 25967  | 0.0       |
| 2026-10 | 25009  | 0.0       |
| 2026-11 | 22712  | 0.0       |
| 2026-12 | 7672   | 0.0       |

`lang` n'est jamais NULL au sens strict. Il reste 1,6 % de codes qui ne disent
rien de la langue (`und`, `zxx`, `mul`). La langue est **declaree** par le
createur, pas detectee, et se presente sous 145 codes avec des variantes
regionales (`en` et `en-US`, `pt-BR`) :

| videos | lang_null_strict | und_zxx_mul | pct_inexploitable | codes_distincts |
|-------:|-----------------:|------------:|------------------:|----------------:|
| 87481  | 0                | 1405        | 1.6               | 145             |

| lang  | videos | pct  |
|-------|-------:|-----:|
| en    | 11998  | 13.7 |
| es    | 8417   | 9.6  |
| ar    | 6952   | 7.9  |
| ja    | 5845   | 6.7  |
| id    | 4083   | 4.7  |
| en-US | 3361   | 3.8  |
| fr    | 3331   | 3.8  |
| ko    | 3142   | 3.6  |
| de    | 3040   | 3.5  |
| pt-BR | 2927   | 3.3  |
| th    | 2914   | 3.3  |
| tr    | 2591   | 3.0  |

Chart FR, 30 derniers jours : 72,5 % des videos declarent le francais.

| pct_fr_en_fr | videos_fr |
|-------------:|----------:|
| 72.5         | 1291      |

### 7c-7e. Pays de chaine

Seule source : `data/ref/channels-*.ndjson`. Il n'en existe **qu'un**, le
releve du 2026-08-17 a 21:54 UTC, fait 20 minutes avant l'arrivee des 30
nouvelles regions. `yt-meta.service` et `yt-meta.timer` ne sont pas installes :
ils sont absents de `systemctl --user list-unit-files 'yt-*'` et leur journal
est vide.

| chaines_ref | dernier_releve | pct_pays_renseigne |
|------------:|----------------|-------------------:|
| 3198        | 2026-08-17     | 71.7               |

| mois_entree | videos | chaine_dans_ref | pays_connu |
|-------------|-------:|----------------:|-----------:|
| 2026-08     | 17595  | 53.9            | 43.9       |
| 2026-09     | 24530  | 28.6            | 25.0       |
| 2026-10     | 23606  | 27.0            | 23.6       |
| 2026-11     | 21329  | 25.3            | 22.2       |
| 2026-12     | 6243   | 25.8            | 22.8       |

| chaines_30j | dans_ref | pct_pays_connu |
|------------:|---------:|---------------:|
| 9765        | 1309     | 11.2           |

Volume qu'un releve complet devrait couvrir, puisque `collect-meta.sh` relit
toutes les chaines deja vues :

| chaines_total | u_releve_complet |
|--------------:|-----------------:|
| 24801         | 497              |

```sql
-- 7a. Champs riches, depuis la passe du 2026-08-17 22h UTC (avant : NULL par construction).
-- collect.sh ecrit topics = [] et tags = [] quand l'API ne renvoie rien : vide = absent.
CREATE TEMP TABLE rr AS
SELECT * FROM raw WHERE ts >= TIMESTAMP '2026-08-17 22:00';
CREATE TEMP TABLE rv AS
SELECT id, arg_max(lang, ts) lang, arg_max(duration_s, ts) d,
       arg_max(len(topics), ts) nt, arg_max(len(tags), ts) ng
FROM rr GROUP BY id;

SELECT 'lignes (video x passe)' base, count(*) n,
       round(100.0 * count(*) FILTER (WHERE lang IS NULL) / count(*), 1) lang_null,
       round(100.0 * count(*) FILTER (WHERE duration_s IS NULL) / count(*), 2) duree_null,
       round(100.0 * count(*) FILTER (WHERE coalesce(len(topics), 0) = 0) / count(*), 1) topics_vides,
       round(100.0 * count(*) FILTER (WHERE coalesce(len(tags), 0) = 0) / count(*), 1) tags_vides
FROM rr
UNION ALL
SELECT 'videos distinctes', count(*),
       round(100.0 * count(*) FILTER (WHERE lang IS NULL) / count(*), 1),
       round(100.0 * count(*) FILTER (WHERE d IS NULL) / count(*), 2),
       round(100.0 * count(*) FILTER (WHERE coalesce(nt, 0) = 0) / count(*), 1),
       round(100.0 * count(*) FILTER (WHERE coalesce(ng, 0) = 0) / count(*), 1)
FROM rv;

-- 7b. lang NULL par mois (videos distinctes vues dans le mois).
SELECT strftime(date_trunc('month', ts), '%Y-%m') mois, count(DISTINCT id) videos,
       round(100.0 * count(DISTINCT id) FILTER (WHERE lang IS NULL) / count(DISTINCT id), 1) lang_null
FROM rr GROUP BY 1 ORDER BY 1;

-- 7c. Pays de chaine. Seule source : data/ref/channels-*.ndjson (vue ch).
SELECT count(*) chaines_ref, strftime(max(ts::TIMESTAMP), '%Y-%m-%d') dernier_releve,
       round(100.0 * count(*) FILTER (WHERE pays IS NOT NULL) / count(*), 1) pct_pays_renseigne
FROM ch;

-- 7d. Couverture du pays de chaine sur les videos du chart, par mois de 1re observation.
WITH v AS (SELECT id, arg_max(channel_id, ts) channel_id, min(ts) e FROM sn GROUP BY id)
SELECT strftime(date_trunc('month', e), '%Y-%m') mois_entree, count(*) videos,
       round(100.0 * count(ch.channel_id) / count(*), 1) chaine_dans_ref,
       round(100.0 * count(ch.pays) / count(*), 1) pays_connu
FROM v LEFT JOIN ch USING (channel_id) GROUP BY 1 ORDER BY 1;

-- 7e. Chaines vues au chart dans les 30 derniers jours.
WITH c AS (SELECT DISTINCT channel_id FROM sn
           WHERE ts >= TIMESTAMP '2026-11-09' AND ts < TIMESTAMP '2026-12-09')
SELECT count(*) chaines_30j, count(ch.channel_id) dans_ref,
       round(100.0 * count(ch.pays) / count(*), 1) pct_pays_connu
FROM c LEFT JOIN ch USING (channel_id);
```

```sql
-- 7f. Valeurs de lang (videos distinctes, derniere valeur) : NULL stricts et codes
-- « sans langue » (und = indetermine, zxx = pas de contenu linguistique).
CREATE TEMP TABLE rv AS
SELECT id, arg_max(lang, ts) lang FROM raw WHERE ts >= TIMESTAMP '2026-08-17 22:00' GROUP BY id;
SELECT count(*) videos, count(*) FILTER (WHERE lang IS NULL) lang_null_strict,
       count(*) FILTER (WHERE lower(lang) IN ('und', 'zxx', 'mul')) und_zxx_mul,
       round(100.0 * count(*) FILTER (WHERE lang IS NULL OR lower(lang) IN ('und', 'zxx', 'mul'))
             / count(*), 1) pct_inexploitable,
       count(DISTINCT lang) codes_distincts
FROM rv;
SELECT lang, count(*) videos, round(100.0 * count(*) / sum(count(*)) OVER (), 1) pct
FROM rv GROUP BY lang ORDER BY 2 DESC LIMIT 12;
-- FR : part des videos du chart francais dont la langue declaree est le francais.
SELECT round(100.0 * count(DISTINCT id) FILTER (WHERE lang ILIKE 'fr%') / count(DISTINCT id), 1) pct_fr_en_fr,
       count(DISTINCT id) videos_fr
FROM raw WHERE region = 'FR' AND ts >= TIMESTAMP '2026-11-09' AND ts < TIMESTAMP '2026-12-09';
```

```sql
-- Chaines distinctes vues au chart (tout l'historique) : volume que collect-meta.sh
-- devrait couvrir (channels.list : 50 chaines = 1 u).
SELECT count(DISTINCT channel_id) chaines_total,
       ceil(count(DISTINCT channel_id) / 50.0)::INT u_releve_complet
FROM sn;
```

## 8. Chaines locales

Pour chaque region : videos distinctes du chart sur les 30 derniers jours,
classees selon le pays declare par leur chaine.
- `locale` : pays de la chaine = region.
- `importee` : pays connu et different.
- `inconnue` : chaine absente du releve, ou pays non declare.
- `locale_parmi_connues` : part locale parmi les videos dont le pays est connu.
  Elle est biaisee vers les chaines anciennes, les seules du releve.
- `locale_aout` et `inconnue_aout` : meme calcul sur les videos vues avant le
  releve, la ou sa couverture est maximale. NULL pour les 30 regions ajoutees
  apres.

| region | videos | locale | importee | inconnue | locale_parmi_connues | locale_aout | inconnue_aout |
|--------|-------:|-------:|---------:|---------:|---------------------:|------------:|--------------:|
| JP     | 1574   | 46.4   | 1.3      | 52.4     | 97.3                 | 76.2        | 20.4          |
| IN     | 1064   | 41.9   | 4.5      | 53.6     | 90.3                 | 81.4        | 12.6          |
| BR     | 1796   | 35.4   | 5.4      | 59.2     | 86.7                 | 61.1        | 25.2          |
| FR     | 1291   | 36.5   | 8.1      | 55.5     | 81.9                 | 48.3        | 24.8          |
| IT     | 769    | 35.4   | 12.4     | 52.3     | 74.1                 | 49.8        | 18.3          |
| US     | 1385   | 29.1   | 12.3     | 58.6     | 70.3                 | 49.0        | 29.8          |
| ES     | 912    | 29.3   | 13.7     | 57.0     | 68.1                 | 41.9        | 16.6          |
| DE     | 1402   | 29.7   | 14.8     | 55.5     | 66.8                 | 48.5        | 16.6          |
| TR     | 734    | 2.9    | 3.3      | 93.9     | 46.7                 | NULL        | NULL          |
| KR     | 935    | 0.9    | 1.3      | 97.9     | 40.0                 | NULL        | NULL          |
| VN     | 386    | 1.6    | 2.3      | 96.1     | 40.0                 | NULL        | NULL          |
| NL     | 409    | 7.8    | 34.0     | 58.2     | 18.7                 | NULL        | NULL          |
| RO     | 372    | 3.0    | 13.4     | 83.6     | 18.0                 | NULL        | NULL          |
| MX     | 1659   | 4.2    | 19.9     | 75.9     | 17.5                 | NULL        | NULL          |
| GB     | 1701   | 5.9    | 33.5     | 60.6     | 15.1                 | 12.3        | 22.1          |
| CA     | 1463   | 4.1    | 37.6     | 58.3     | 9.8                  | 6.5         | 23.6          |
| AR     | 1411   | 2.3    | 24.1     | 73.6     | 8.6                  | NULL        | NULL          |
| CO     | 1382   | 2.4    | 28.7     | 68.9     | 7.7                  | NULL        | NULL          |
| TH     | 926    | 0.5    | 6.8      | 92.7     | 7.4                  | NULL        | NULL          |
| IE     | 303    | 2.0    | 54.5     | 43.6     | 3.5                  | NULL        | NULL          |
| AT     | 909    | 1.7    | 53.8     | 44.6     | 3.0                  | NULL        | NULL          |
| CL     | 1321   | 0.9    | 31.0     | 68.1     | 2.9                  | NULL        | NULL          |
| PH     | 455    | 0.4    | 22.0     | 77.6     | 2.0                  | NULL        | NULL          |
| DK     | 321    | 0.6    | 40.5     | 58.9     | 1.5                  | NULL        | NULL          |
| ZA     | 372    | 0.5    | 35.5     | 64.0     | 1.5                  | NULL        | NULL          |
| EG     | 992    | 0.1    | 8.2      | 91.7     | 1.2                  | NULL        | NULL          |
| FI     | 303    | 0.3    | 27.7     | 71.9     | 1.2                  | NULL        | NULL          |
| MA     | 964    | 0.1    | 10.4     | 89.5     | 1.0                  | NULL        | NULL          |
| NO     | 303    | 0.3    | 51.5     | 48.2     | 0.6                  | NULL        | NULL          |
| BE     | 348    | 0.3    | 53.4     | 46.3     | 0.5                  | 1.9         | 14.5          |
| CH     | 323    | 0.0    | 52.3     | 47.7     | 0.0                  | 0.5         | 10.6          |
| CZ     | 335    | 0.0    | 12.2     | 87.8     | 0.0                  | NULL        | NULL          |
| GR     | 310    | 0.0    | 21.3     | 78.7     | 0.0                  | NULL        | NULL          |
| HU     | 328    | 0.0    | 12.8     | 87.2     | 0.0                  | NULL        | NULL          |
| ID     | 1298   | 0.0    | 5.8      | 94.2     | 0.0                  | NULL        | NULL          |
| NG     | 342    | 0.0    | 32.7     | 67.3     | 0.0                  | NULL        | NULL          |
| PL     | 576    | 0.0    | 6.4      | 93.6     | 0.0                  | NULL        | NULL          |
| PT     | 345    | 0.0    | 39.1     | 60.9     | 0.0                  | NULL        | NULL          |
| SA     | 1002   | 0.0    | 15.4     | 84.6     | 0.0                  | NULL        | NULL          |
| SE     | 391    | 0.0    | 36.8     | 63.2     | 0.0                  | NULL        | NULL          |
| TW     | 602    | 0.0    | 4.3      | 95.7     | 0.0                  | NULL        | NULL          |
| UA     | 521    | 0.0    | 6.0      | 94.0     | 0.0                  | NULL        | NULL          |

Pour les 12 regions d'origine, la part locale « parmi connues » va de 97,3 %
(JP) a 0,0 % (CH) ; la France est a 81,9 %. Pour les 30 regions ajoutees le
2026-08-17, la mesure n'existe pas : leurs chaines n'ont jamais ete relevees
(43,6 a 97,9 % d'inconnues). Le « produit ici contre importe » ne repose
aujourd'hui que sur les chaines vues dans 12 pays avant le 17 aout.

```sql
-- Par region, videos distinctes du chart sur les 30 derniers jours, selon le pays
-- declare par la chaine (vue ch, releve unique du 2026-08-17).
-- locale = pays chaine = region ; importee = pays connu et different ;
-- inconnue = chaine absente du releve ou pays non declare.
-- locale_parmi_connues : biaisee vers les chaines anciennes (seules au releve).
-- aout : meme calcul sur les videos vues avant le releve (couverture maximale).
WITH m AS (
  SELECT region, id, arg_max(channel_id, ts) channel_id FROM sn
  WHERE ts >= TIMESTAMP '2026-11-09' AND ts < TIMESTAMP '2026-12-09' GROUP BY 1, 2),
a AS (
  SELECT region, id, arg_max(channel_id, ts) channel_id FROM sn
  WHERE ts < TIMESTAMP '2026-08-17 22:00' GROUP BY 1, 2),
jm AS (SELECT m.region, ch.pays FROM m LEFT JOIN ch USING (channel_id)),
ja AS (SELECT a.region, ch.pays FROM a LEFT JOIN ch USING (channel_id)),
ra AS (SELECT region,
              round(100.0 * count(*) FILTER (WHERE pays = region) / count(*), 1) locale_aout,
              round(100.0 * count(*) FILTER (WHERE pays IS NULL) / count(*), 1) inconnue_aout
       FROM ja GROUP BY region)
SELECT jm.region, count(*) videos,
       round(100.0 * count(*) FILTER (WHERE pays = jm.region) / count(*), 1) locale,
       round(100.0 * count(*) FILTER (WHERE pays IS NOT NULL AND pays <> jm.region) / count(*), 1) importee,
       round(100.0 * count(*) FILTER (WHERE pays IS NULL) / count(*), 1) inconnue,
       round(100.0 * count(*) FILTER (WHERE pays = jm.region) / nullif(count(pays), 0), 1) locale_parmi_connues,
       any_value(ra.locale_aout) locale_aout, any_value(ra.inconnue_aout) inconnue_aout
FROM jm LEFT JOIN ra USING (region)
GROUP BY jm.region ORDER BY locale_parmi_connues DESC NULLS LAST, jm.region;
```

Une video peut changer de `channel_id` : 181 l'ont fait au cours de leur
presence au chart, d'ou `arg_max(channel_id, ts)` ci-dessus.

| videos_multi_chaine |
|--------------------:|
| 181                 |

```sql
-- Videos dont le channel_id a change au cours de leur presence au chart.
SELECT count(*) videos_multi_chaine FROM (
  SELECT id FROM sn GROUP BY id HAVING count(DISTINCT channel_id) > 1);
```

## 9. Sauvegarde et stockage

### Volumes (2026-12-09 02:10 CET)

| Poste | Octets | Mo |
|---|---:|---:|
| `data/raw/` (2 538 `.ndjson.gz` + 73 `.ndjson` en clair) | 815 485 908 | 815,5 |
| `data/yt.duckdb` | 140 521 472 | 140,5 |
| reste de `data/` (`ref/` 948 915, `corrompu/` 68 555, verrous vides) | 1 017 470 | 1,0 |
| **total `data/`** | **957 024 850** | **957,0** |
| `web/data/` (regenere par l'export, hors perimetre) | 44 462 926 | 44,5 |

### Croissance

`data/raw/` compresse, par jour UTC (fichiers `.gz` des 30 derniers jours ;
les jours 15-18/11 sont le trou ; 06/12 n'est gzippe qu'en partie et 07-08/12
pas encore, la compression se fait a J+2) :

| jour | octets | passes | octets/passe |
|---|---:|---:|---:|
| 2026-11-09 | 7825738 | 24 | 326072 |
| 2026-11-10 | 7680770 | 24 | 320032 |
| 2026-11-11 | 2239173 | 7 | 319881 |
| 2026-11-12 | 1917706 | 6 | 319617 |
| 2026-11-13 | 870206 | 3 | 290068 |
| 2026-11-14 | 563732 | 2 | 281866 |
| 2026-11-19 | 2207231 | 7 | 315318 |
| 2026-11-20 | 7477054 | 24 | 311543 |
| 2026-11-21 | 7487913 | 24 | 311996 |
| 2026-11-22 | 7482127 | 24 | 311755 |
| 2026-11-23 | 7445981 | 24 | 310249 |
| 2026-11-24 | 7393030 | 24 | 308042 |
| 2026-11-25 | 7544976 | 24 | 314374 |
| 2026-11-26 | 7626754 | 24 | 317781 |
| 2026-11-27 | 7638162 | 24 | 318256 |
| 2026-11-28 | 7577279 | 24 | 315719 |
| 2026-11-29 | 7605720 | 24 | 316905 |
| 2026-11-30 | 6980345 | 22 | 317288 |
| 2026-12-01 | 6258145 | 20 | 312907 |
| 2026-12-02 | 952209 | 3 | 317403 |
| 2026-12-03 | 3263262 | 11 | 296660 |
| 2026-12-04 | 5980282 | 19 | 314751 |
| 2026-12-05 | 7460290 | 24 | 310845 |
| 2026-12-06 | 308355 | 1 | 308355 |

| Flux | Mesure | Par jour |
|---|---|---:|
| `data/raw/` compresse | mediane des 13 jours a 24 passes : 7 544 976 o (min 7 393 030, max 7 825 738) | **7,5 Mo** |
| `data/raw/` en clair, avant gzip | mediane 1 440 365 o par passe (73 passes) x 24 | 34,6 Mo, transitoires (2 jours) |
| `data/yt.duckdb` | 140 521 472 o / 4 926 708 lignes = 28,5 o par ligne, x 50 400 lignes/j (42 x 50 x 24) | 1,4 Mo (derive, pas date) |
| **Total durable** | | **~9 Mo/j, ~3,3 Go/an** |

Le run 01 ajoutera environ 38 000 releves par jour (point 5) ; leur taille
dependra de leur format et sera a mesurer apres sa mise en route.

### Sauvegarde existante : aucune

| Recherche | Resultat |
|---|---|
| restic, borg, borgmatic, rclone, duplicity, duplicati, kopia, timeshift, deja-dup, rsnapshot, rdiff-backup | absents |
| rsync | `/usr/bin/rsync`, present mais utilise par rien |
| crontab utilisateur | aucune |
| `/etc/cron.d`, `cron.daily`, `cron.weekly` | anacron, e2scrub_all, sysstat, apt-compat, brave-browser, dpkg, logrotate, man-db : aucune sauvegarde |
| timers systeme | 11, aucun de sauvegarde (`dpkg-db-backup` ne couvre que la base dpkg) |
| timers utilisateur | `yt-collect.timer` seul |
| configs `~/.config/{restic,borg,borgmatic,rclone,deja-dup,kopia}`, `/etc/restic` | absentes |
| depot git distant | code seulement : `data/` est dans `.gitignore` |

Deux coupures ont deja detruit des passes : les gzip de 0 octet du 30/11 et
le fichier rempli d'octets nuls du 03/12 (cf. commentaires de
`bin/collect.sh`). Le risque n'est pas theorique.

### Disques

| Disque | Taille | Etat |
|---|---|---|
| `nvme1n1` (INTEL SSDPEKNW512G8H) | 476,9 Go | systeme : LVM, `/` ext4 452 Go, **88 Go libres (80 % utilise)** ; porte `data/` |
| `nvme0n1` (SSSTC CL1-3D128-Q11) | 119,2 Go | une partition `crypto_LUKS`, **non deverrouillee, non montee** |
| amovible | - | aucun (`RM=0` partout, rien sous `/media`, `/mnt`, `/run/media`) |

```bash
du -sb data/raw data/yt.duckdb data/ref data/corrompu web/data
find data/raw -maxdepth 1 -name '*.ndjson.gz' | wc -l; find data/raw -maxdepth 1 -name '*.ndjson' | wc -l
# Par jour UTC (le nom du fichier porte le slot) :
find data/raw -maxdepth 1 -name '*.ndjson.gz' -printf '%f %s\n' \
  | awk '{d=substr($1,1,10); if (d>="2026-11-09" && d<="2026-12-08") {s[d]+=$2; n[d]++}}
         END {for (d in s) printf "%s %d %d %d\n", d, s[d], n[d], s[d]/n[d]}' | sort
# Octets par passe en clair (mediane) :
find data/raw -maxdepth 1 -name '*.ndjson' -printf '%s\n' | sort -n \
  | awk '{a[NR]=$1} END {print a[int((NR+1)/2)]}'
df -hP data/
lsblk -o NAME,SIZE,TYPE,FSTYPE,RM,TRAN,MOUNTPOINTS,MODEL
findmnt -l -o TARGET,SOURCE,FSTYPE | grep -E '/media|/mnt|/run/media'
for b in restic borg borgmatic rsync rclone duplicity duplicati kopia timeshift deja-dup rsnapshot rdiff-backup; do
  command -v $b || echo "$b absent"; done
crontab -l; ls /etc/cron.d /etc/cron.daily /etc/cron.weekly
systemctl list-timers --all; systemctl --user list-timers --all
systemctl --user list-unit-files 'yt-*'
```

## Recommandations pour les runs 01 a 05

### Hypotheses de depart

| Hypothese | Mesure | Verdict |
|---|---|---|
| Suivi 7 jours <= 3 000 u/j | mediane 761 u/j, pire jour 838 u/j (point 5) | **tenue**, marge x3,6 |
| `lang` remplie a plus de 90 % | 100 % non NULL depuis le 2026-08-17 22h ; 98,4 % hors `und`/`zxx`/`mul` (point 7) | **tenue** |
| Au moins 30 % des videos sortent des charts avant 7 jours | 96,4 % (96,0 % sur les fenetres sans trou) ; duree mediane au chart : 22 h (point 4) | **tenue, tres au-dela** |

Aucune des trois hypotheses n'est contredite. Les chiffres ci-dessous
contredisent en revanche `README.md` et `docs/runs/README.md`.

### Ce qui contredit les documents existants

1. **Le pays de chaine n'est pas collecte en continu.** `docs/runs/README.md`
   le dit « DEJA collecte » et `README.md` annonce « 78 % de remplissage ».
   En realite il n'existe qu'un releve, du 17/08 a 21:54 UTC (3 198 chaines,
   71,7 % de pays declares), et `yt-meta` n'est pas installe. Seules 11,2 %
   des chaines vues ces 30 jours ont un pays connu, et la part locale est
   inmesurable pour 30 regions sur 42 (point 8).
2. **Le tableau « Quota et volume » du README est faux pour `collect-meta.sh`.**
   Il annonce ~80 u/j pour 3 200 chaines, mais le script ne tourne pas :
   consommation reelle 0, total reel ~1 008 u/j. Reinstalle tel quel, il
   relirait les 24 801 chaines deja vues, soit 497 u/j, et ce chiffre croit
   avec l'historique. Il lit aussi tout `data/raw` par `read_json_auto` et
   ouvre `yt.duckdb` sous son seul `.meta.lock`, **sans le verrou d'export** :
   c'est contraire a `CLAUDE.md`, et il ferait echouer une ingestion
   concurrente.
3. **Completude : 84,9 %, pas pres de 100 %.** 465 heures sont perdues en 30
   trous, dont 128 h du 14 au 19/11. Seuls 5 des 30 derniers jours ont un
   arriere de 8 jours sans trou.
4. **`duration_s <= 180` ne detecte pas les Shorts** : 62,3 % de ces videos
   sont de la Musique ; 9,3 % seulement durent 60 s ou moins (point 6a).

### Par run

- **Run 01 (suivi 7 jours).** Dimensionner sur ~780 nouvelles videos par jour,
  soit ~38 000 releves et 760 a 840 u/j. Meme 1 626 entrees par jour
  soutenues (le pic de rattrapage) ne couteraient que ~1 600 u/j. Budget
  total, avec `collect-meta` reinstalle tel quel : 1 008 + 497 + 838 = 2 343 u/j,
  sous le plafond de 7 000. La variante qui saute les releves des videos
  presentes au chart a cette heure-la reduit la mediane de 42 % (439 u/j),
  mais couple le suivi aux passes du chart, et la marge la rend inutile :
  garder la version simple. Urgence : chaque jour sans suivi perd ~780
  trajectoires, puisque 96 % des videos sortent du chart avant 7 jours.
- **Run 02 (robustesse).** En priorite : installer `yt-meta` (timer + unite)
  apres l'avoir mis sous le verrou d'export et rendu incremental. Il suffit de
  relever les chaines jamais vues, environ 9 765 en 30 jours, plus une
  rotation lente des anciennes ; un releve complet coute 497 u/j. Marquer les
  trous (465 h) pour que « absent du chart » ne se confonde pas avec « pas de
  passe ». Corriger le tableau de quota du README. Signaler la passe partielle
  `2026-12-03T20` (445 lignes). `bin/db.sh` pose aussi deux problemes : il
  reecrit les vues de `sql/init.sql` dans `yt.duckdb` a chaque appel, et il ne
  prend pas le verrou d'export. Une session interactive ouverte pendant une
  passe fait donc echouer l'ingestion. La forme sure est celle du point 0.
  (Fait au run 02 : trous marques, verrou dans `bin/db.sh`. `yt-meta` incremental installe
  le 28/12/2026.)
- **Run 03 (sauvegarde).** Voir plus bas.
- **Run 04 (permeabilite linguistique).** `lang` est exploitable (100 %
  remplie), mais elle est declarative. La normaliser sur la sous-etiquette
  primaire (`en-US` -> `en`, `pt-BR` -> `pt`) avant toute agregation : il y a
  145 codes. Sur le chart FR, 72,5 % des videos declarent le francais. Toute
  analyse par pays de chaine attend que `yt-meta` tourne (run 02).
- **Run 05 (diffusion jeux/artistes, clusters).** Non identifies sur les 30
  derniers jours : 30,5 % en Gaming (3 470 videos) et 22,8 % en Musique (1 592).
  Ce sont environ 170 videos par jour a traiter par embeddings ; la France est
  mieux couverte (20,8 % et 13,6 %). En Musique, l'artiste est trouve pour
  77,2 % des videos mais le genre musical pour 4,5 % seulement : raisonner par
  artiste, pas par genre. Ne pas utiliser `duration_s <= 180` comme critere
  « Short » ; prendre `arg_max(channel_id, ts)`, car 181 videos ont change de
  chaine.

### Recommandation de sauvegarde (run 03)

- **Perimetre.** A sauvegarder : `data/raw/` (815,5 Mo, irremplacable),
  `data/ref/` (0,9 Mo, dont le seul releve de chaines date) et
  `data/corrompu/` (69 Ko, pieces d'incident), plus `etc/` (deja dans git).
  A exclure : `yt.duckdb` (140,5 Mo), reconstructible depuis `data/raw` (~30 s
  selon le README) et incoherent s'il est copie pendant une ingestion ; et
  `web/data/`, regenere. La cle `~/.config/yt/env` ne doit pas aller dans la
  meme sauvegarde que les donnees si celle-ci n'est pas chiffree.
- **Volume.** ~0,82 Go aujourd'hui, ~9 Mo/j, ~3,3 Go/an, plus le flux du
  run 01 a mesurer. N'importe quelle destination tient des annees.
- **Frequence.** Une passe perdue l'est pour toujours. Une sauvegarde
  quotidienne expose donc jusqu'a 24 passes. Une sauvegarde apres chaque
  export transfere ~1,4 Mo (la passe en clair), puis ~0,3 Mo a J+2 quand la
  passe est gzippee, sous un autre nom : c'est negligeable. Recommande :
  sauvegarde locale incrementale apres chaque passe (sous le verrou d'export)
  et copie hors site quotidienne.
- **Cible locale.** Le second SSD (`nvme0n1`, 119 Go, LUKS, non monte) est le
  seul support physique distinct disponible. Les 88 Go libres de `/` ne
  protegent de rien : c'est le meme disque.
- **Outil.** Aucun n'est installe. `rsync`, present, suffit pour une copie
  locale. Pour le hors site chiffre, avec deduplication et `check` de
  restauration, il faut une dependance nouvelle (restic par exemple) a
  justifier au run 03.
- **Hors site.** Disque externe, autre machine ou stockage objet : c'est une
  decision utilisateur, comme le prevoit `docs/runs/README.md`, point 1.
