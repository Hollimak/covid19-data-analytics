-- =====================================================================
-- Consultas analíticas — COVID-19 Santa Catarina
-- Pré-requisito: ter executado  SELECT * FROM funcao_dados('sua_chave');
-- e, na MESMA sessão (ou antes de abrir a sessão):
--     SET app.chave_cripto = 'sua_chave';
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1. Top 10 municípios por casos e participação no total
--    (função de janela: SUM() OVER ())
-- ---------------------------------------------------------------------
SELECT nome_municipio,
       COUNT(*)                                                   AS casos,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2)         AS pct_do_total
FROM dados_view
GROUP BY nome_municipio
ORDER BY casos DESC
LIMIT 10;


-- ---------------------------------------------------------------------
-- 2. Evolução mensal: casos, variação vs. mês anterior, média móvel (3m)
--    e acumulado  (CTE + LAG + AVG/SUM com moldura de janela)
--    Data de referência: início dos sintomas.
-- ---------------------------------------------------------------------
WITH mensal AS (
    SELECT DATE_TRUNC('month', data_inicio_sintomas)::DATE AS mes,
           COUNT(*)                                        AS casos
    FROM dados_view
    WHERE data_inicio_sintomas IS NOT NULL
    GROUP BY 1
)
SELECT mes,
       casos,
       casos - LAG(casos) OVER (ORDER BY mes)                               AS variacao_mes_anterior,
       ROUND(AVG(casos) OVER (ORDER BY mes ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 1) AS media_movel_3m,
       SUM(casos) OVER (ORDER BY mes)                                       AS acumulado
FROM mensal
ORDER BY mes;


-- ---------------------------------------------------------------------
-- 3. Perfil por faixa etária e sexo: casos, internação, UTI e óbito
--    (CTE + CASE para criar faixas + agregação condicional)
-- ---------------------------------------------------------------------
WITH base AS (
    SELECT sexo,
           CASE WHEN idade < 20 THEN '0-19'
                WHEN idade < 40 THEN '20-39'
                WHEN idade < 60 THEN '40-59'
                ELSE '60+' END AS faixa_etaria,
           internado, internado_uti, obito
    FROM dados_view
)
SELECT faixa_etaria,
       sexo,
       COUNT(*)                                                       AS casos,
       COUNT(*) FILTER (WHERE internado)                              AS internados,
       COUNT(*) FILTER (WHERE internado_uti)                          AS em_uti,
       COUNT(*) FILTER (WHERE obito)                                  AS obitos,
       ROUND(100.0 * COUNT(*) FILTER (WHERE internado) / COUNT(*), 2) AS pct_internacao
FROM base
GROUP BY faixa_etaria, sexo
ORDER BY faixa_etaria, sexo;


-- ---------------------------------------------------------------------
-- 4. Os 3 municípios com mais casos em cada regional de saúde
--    (RANK/ROW_NUMBER com PARTITION BY)
-- ---------------------------------------------------------------------
WITH por_municipio AS (
    SELECT regional, nome_municipio, COUNT(*) AS casos
    FROM dados_view
    GROUP BY regional, nome_municipio
),
ranqueado AS (
    SELECT *,
           ROW_NUMBER() OVER (PARTITION BY regional ORDER BY casos DESC) AS posicao
    FROM por_municipio
)
SELECT regional, posicao, nome_municipio, casos
FROM ranqueado
WHERE posicao <= 3
ORDER BY regional, posicao;


-- ---------------------------------------------------------------------
-- 5. Tempo entre início dos sintomas e resultado, por tipo de teste
--    (mediana e percentil 90 com PERCENTILE_CONT)
-- ---------------------------------------------------------------------
SELECT tipo_teste,
       COUNT(*)                                                           AS casos,
       PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY dias)                  AS mediana_dias,
       PERCENTILE_CONT(0.9) WITHIN GROUP (ORDER BY dias)                  AS p90_dias
FROM (
    SELECT tipo_teste,
           (data_resultado::DATE - data_inicio_sintomas) AS dias
    FROM dados_view
    WHERE data_inicio_sintomas IS NOT NULL
      AND data_resultado IS NOT NULL
      AND data_resultado::DATE >= data_inicio_sintomas      -- descarta datas inconsistentes
) t
GROUP BY tipo_teste
ORDER BY casos DESC;


-- ---------------------------------------------------------------------
-- 6. Mix de testes: PCR x teste rápido x ambos x nenhum
-- ---------------------------------------------------------------------
SELECT CASE WHEN fez_pcr AND fez_teste_rapido THEN 'PCR + teste rápido'
            WHEN fez_pcr                      THEN 'Somente PCR'
            WHEN fez_teste_rapido             THEN 'Somente teste rápido'
            ELSE 'Nenhum / não informado' END AS exames,
       COUNT(*)                                           AS casos,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS pct
FROM dados_view
GROUP BY 1
ORDER BY casos DESC;


-- ---------------------------------------------------------------------
-- 7. Pacientes internados: tempo de UTI e desfecho
-- ---------------------------------------------------------------------
SELECT paciente_id,
       nome_municipio,
       data_internacao,
       data_entrada_uti,
       data_saida_uti,
       (data_saida_uti - data_entrada_uti) AS dias_uti,
       CASE WHEN obito THEN 'Óbito' WHEN recuperado THEN 'Recuperado' ELSE 'Em acompanhamento' END AS desfecho
FROM dados_view
WHERE internado_uti
ORDER BY dias_uti DESC NULLS LAST;
