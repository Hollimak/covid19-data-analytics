-- =====================================================================
-- Exporta as tabelas do modelo estrela (fato + dimensão) para o Power BI
-- Pré-requisito: funcao_dados('sua_chave') executada e, na sessão:
--     SET app.chave_cripto = 'sua_chave';
-- Rodar no psql, a partir da pasta onde os CSVs devem ser gravados:
--     \i sql/Exportar_para_PowerBI.sql
-- Observações:
--  * bairro e sintomas ficam de FORA de propósito (minimização de dados).
--  * Na dimensão, cada município aparece 1 vez: se a fonte trouxer o mesmo
--    município em regionais diferentes (ocorre com 1 caso de Joinville),
--    vale a regional mais frequente.
-- =====================================================================

-- Dimensão município (1 linha por código IBGE)
\copy (SELECT codigo_ibge, municipio, regional, latitude, longitude FROM (SELECT codigo_ibge, nome_municipio AS municipio, regional, latitude, longitude, ROW_NUMBER() OVER (PARTITION BY codigo_ibge ORDER BY COUNT(*) DESC) AS rn FROM dados_view GROUP BY codigo_ibge, nome_municipio, regional, latitude, longitude) t WHERE rn = 1 ORDER BY municipio) TO 'dim_municipio.csv' CSV HEADER ENCODING 'UTF8'

-- Fato casos (1 linha por caso confirmado)
\copy (SELECT paciente_id, data_inicio_sintomas, data_resultado::DATE AS data_resultado, idade, CASE WHEN idade < 20 THEN '0-19' WHEN idade < 40 THEN '20-39' WHEN idade < 60 THEN '40-59' ELSE '60+' END AS faixa_etaria, INITCAP(sexo) AS sexo, codigo_ibge, CASE tipo_teste WHEN 'BIOLOGIA MOLECULAR (RT-PCR)' THEN 'RT-PCR' WHEN 'IMUNOLOGICO (TESTE RAPIDO)' THEN 'Teste rápido' WHEN 'NAO SE APLICA' THEN 'Não se aplica' ELSE 'Ignorado' END AS tipo_teste, fez_pcr::INT AS fez_pcr, fez_teste_rapido::INT AS fez_teste_rapido, internado::INT AS internado, internado_uti::INT AS internado_uti, obito::INT AS obito, recuperado::INT AS recuperado, (data_resultado::DATE - data_inicio_sintomas) AS dias_sintoma_ate_resultado FROM dados_view ORDER BY paciente_id) TO 'fato_casos.csv' CSV HEADER ENCODING 'UTF8'
