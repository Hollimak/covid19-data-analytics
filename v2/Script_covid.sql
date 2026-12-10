-- =====================================================================
-- Projeto COVID-19 Santa Catarina — ETL em PostgreSQL (PL/pgSQL)
-- Autor: Nicolas Vinicius Nogueira Alves
--
-- Uso:
--   SELECT * FROM funcao_dados('minha_chave_secreta');
--   SELECT * FROM funcao_dados('minha_chave_secreta', '/caminho/dadoscovid.csv');
--
-- O que a função faz:
--   1. Cria a tabela de staging, importa o CSV (COPY) e limpa 'NULL'/vazios;
--   2. Normaliza os dados em 7 tabelas tipadas, preservando o ID original;
--   3. Criptografa os dados sensíveis (pgcrypto) já na carga;
--   4. Cria índices;
--   5. Valida a carga (contagem de linhas em todas as tabelas);
--   6. Cria a view dados_view (desnormaliza + descriptografa);
--   7. Remove o staging (que guardaria os dados em texto puro);
--   8. Retorna o conteúdo da view.
--
-- A chave NÃO fica no código: é passada por parâmetro e guardada só na
-- sessão (app.chave_cripto), de onde a view a lê para descriptografar.
-- =====================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE OR REPLACE FUNCTION funcao_dados(
    p_chave   TEXT,
    p_arquivo TEXT DEFAULT '/dados/dadoscovid.csv'
)
RETURNS TABLE
(
    paciente_id                INT,
    data_inicio_sintomas       DATE,
    sintomas                   VARCHAR,
    comorbidades               VARCHAR,
    gestante                   VARCHAR,
    sexo                       VARCHAR,
    idade                      INT,
    raca                       VARCHAR,
    bairro                     VARCHAR,
    codigo_ibge                INT,
    nome_municipio             VARCHAR,
    latitude                   NUMERIC,
    longitude                  NUMERIC,
    estado                     VARCHAR,
    regional                   VARCHAR,
    data_coleta                DATE,
    data_resultado             TIMESTAMP,
    criterio_confirmacao       VARCHAR,
    tipo_teste                 VARCHAR,
    fez_teste_rapido           BOOLEAN,
    fez_pcr                    BOOLEAN,
    municipio_notificacao      VARCHAR,
    codigo_ibge_notificacao    INT,
    latitude_notificacao       NUMERIC,
    longitude_notificacao      NUMERIC,
    classificacao              VARCHAR,
    origem_esus                BOOLEAN,
    origem_sivep               BOOLEAN,
    origem_lacen               BOOLEAN,
    origem_laboratorio_privado BOOLEAN,
    nom_laboratorio            VARCHAR,
    internado                  BOOLEAN,
    internado_uti              BOOLEAN,
    data_internacao            DATE,
    data_entrada_uti           DATE,
    regional_saude             VARCHAR,
    data_evolucao_caso         DATE,
    data_saida_uti             DATE,
    recuperado                 BOOLEAN,
    obito                      BOOLEAN,
    data_obito                 DATE
)
AS $$
#variable_conflict use_column
DECLARE
    v_staging INT;
    v_tabela  TEXT;
    v_qtd     INT;
    v_col     TEXT;
BEGIN
    IF p_chave IS NULL OR length(p_chave) < 8 THEN
        RAISE EXCEPTION 'Informe uma chave de criptografia com pelo menos 8 caracteres.';
    END IF;

    -- guarda a chave na sessão (a view lê daqui; nada fica gravado no código)
    PERFORM set_config('app.chave_cripto', p_chave, false);

    -- ------------------------------------------------------------------
    -- Limpeza (reexecução segura)
    -- ------------------------------------------------------------------
    DROP VIEW  IF EXISTS dados_view;
    DROP TABLE IF EXISTS obito, recuperados, internacoes, notificacoes,
                         resultados_testes, localizacao, pacientes, dados_paciente CASCADE;

    -- ------------------------------------------------------------------
    -- 1. STAGING: espelho do CSV (tudo texto; a tipagem acontece na carga)
    -- ------------------------------------------------------------------
    CREATE TABLE dados_paciente (
        id                                SERIAL PRIMARY KEY,
        data_publicacao                   TEXT,
        recuperados                       TEXT,
        data_inicio_sintomas              TEXT,
        data_coleta                       TEXT,
        sintomas                          TEXT,
        comorbidades                      TEXT,
        gestante                          TEXT,
        internacao                        TEXT,
        internacao_uti                    TEXT,
        sexo                              TEXT,
        municipio                         TEXT,
        obito                             TEXT,
        data_obito                        TEXT,
        idade                             TEXT,
        regional                          TEXT,
        raca                              TEXT,
        data_resultado                    TEXT,
        codigo_ibge_municipio             TEXT,
        latitude                          TEXT,
        longitude                         TEXT,
        estado                            TEXT,
        criterio_confirmacao              TEXT,
        tipo_teste                        TEXT,
        municipio_notificacao             TEXT,
        codigo_ibge_municipio_notificacao TEXT,
        latitude_notificacao              TEXT,
        longitude_notificacao             TEXT,
        classificacao                     TEXT,
        origem_esus                       TEXT,
        origem_sivep                      TEXT,
        origem_lacen                      TEXT,
        origem_laboratorio_privado        TEXT,
        nom_laboratorio                   TEXT,
        fez_teste_rapido                  TEXT,
        fez_pcr                           TEXT,
        data_internacao                   TEXT,
        data_entrada_uti                  TEXT,
        regional_saude                    TEXT,
        data_evolucao_caso                TEXT,
        data_saida_uti                    TEXT,
        bairro                            TEXT
    );

    EXECUTE format($copy$
        COPY dados_paciente (
            data_publicacao, recuperados, data_inicio_sintomas, data_coleta, sintomas,
            comorbidades, gestante, internacao, internacao_uti, sexo, municipio, obito,
            data_obito, idade, regional, raca, data_resultado, codigo_ibge_municipio,
            latitude, longitude, estado, criterio_confirmacao, tipo_teste,
            municipio_notificacao, codigo_ibge_municipio_notificacao, latitude_notificacao,
            longitude_notificacao, classificacao, origem_esus, origem_sivep, origem_lacen,
            origem_laboratorio_privado, nom_laboratorio, fez_teste_rapido, fez_pcr,
            data_internacao, data_entrada_uti, regional_saude, data_evolucao_caso,
            data_saida_uti, bairro
        ) FROM %L DELIMITER ';' CSV HEADER
    $copy$, p_arquivo);

    -- Limpeza do staging: o CSV traz o texto literal 'NULL' e campos vazios
    -- misturados; ambos viram NULL de verdade antes da conversão de tipos.
    FOR v_col IN
        SELECT column_name FROM information_schema.columns
        WHERE table_schema = current_schema() AND table_name = 'dados_paciente'
          AND column_name <> 'id'
    LOOP
        EXECUTE format('UPDATE dados_paciente SET %I = NULL WHERE %I IN (''NULL'', '''')', v_col, v_col);
    END LOOP;

    -- ------------------------------------------------------------------
    -- 2. TABELAS NORMALIZADAS (tipos corretos)
    -- ------------------------------------------------------------------
    CREATE TABLE pacientes (
        id                    INT PRIMARY KEY,           -- ID do staging, preservado
        data_inicio_sintomas  DATE,
        comorbidades          VARCHAR(255),
        gestante              VARCHAR(255),
        sintomas_criptografado BYTEA,
        sexo_criptografado     BYTEA,
        idade_criptografado    BYTEA,
        raca_criptografado     BYTEA,
        bairro_criptografado   BYTEA
    );

    CREATE TABLE localizacao (
        id          SERIAL PRIMARY KEY,
        paciente_id INT NOT NULL REFERENCES pacientes(id),
        codigo_ibge INT,
        nome_municipio VARCHAR(255),
        latitude    NUMERIC(11,8),
        longitude   NUMERIC(11,8),
        estado      VARCHAR(50),
        regional    VARCHAR(255)
    );

    CREATE TABLE resultados_testes (
        id          SERIAL PRIMARY KEY,
        paciente_id INT NOT NULL REFERENCES pacientes(id),
        data_coleta DATE,
        data_resultado TIMESTAMP,
        criterio_confirmacao VARCHAR(255),
        tipo_teste  VARCHAR(100),
        fez_teste_rapido BOOLEAN,
        fez_pcr     BOOLEAN
    );

    CREATE TABLE notificacoes (
        id          SERIAL PRIMARY KEY,
        paciente_id INT NOT NULL REFERENCES pacientes(id),
        municipio_notificacao   VARCHAR(255),
        codigo_ibge_notificacao INT,
        latitude_notificacao    NUMERIC(11,8),
        longitude_notificacao   NUMERIC(11,8),
        classificacao VARCHAR(50),
        origem_esus   BOOLEAN,
        origem_sivep  BOOLEAN,
        origem_lacen  BOOLEAN,
        origem_laboratorio_privado BOOLEAN,
        nom_laboratorio VARCHAR(255)
    );

    CREATE TABLE internacoes (
        id          SERIAL PRIMARY KEY,
        paciente_id INT NOT NULL REFERENCES pacientes(id),
        internado     BOOLEAN,
        internado_uti BOOLEAN,
        data_internacao    DATE,
        data_entrada_uti   DATE,
        regional_saude     VARCHAR(255),
        data_evolucao_caso DATE,
        data_saida_uti     DATE
    );

    CREATE TABLE recuperados (
        id          SERIAL PRIMARY KEY,
        paciente_id INT NOT NULL REFERENCES pacientes(id),
        recuperado  BOOLEAN
    );

    CREATE TABLE obito (
        id          SERIAL PRIMARY KEY,
        paciente_id INT NOT NULL REFERENCES pacientes(id),
        obito       BOOLEAN,
        data_obito  DATE
    );

    -- ------------------------------------------------------------------
    -- 3. CARGA: sem DISTINCT, usando o ID do staging em todas as tabelas.
    --    Dados sensíveis são criptografados já na inserção (nunca ficam
    --    em texto puro nas tabelas normalizadas).
    -- ------------------------------------------------------------------
    INSERT INTO pacientes (id, data_inicio_sintomas, comorbidades, gestante,
                           sintomas_criptografado, sexo_criptografado, idade_criptografado,
                           raca_criptografado, bairro_criptografado)
    SELECT dp.id,
           NULLIF(dp.data_inicio_sintomas, 'IGNORADO')::DATE,
           dp.comorbidades,
           dp.gestante,
           pgp_sym_encrypt(dp.sintomas, p_chave),
           pgp_sym_encrypt(dp.sexo,     p_chave),
           pgp_sym_encrypt(dp.idade,    p_chave),
           pgp_sym_encrypt(dp.raca,     p_chave),
           pgp_sym_encrypt(dp.bairro,   p_chave)
    FROM dados_paciente dp;

    INSERT INTO localizacao (paciente_id, codigo_ibge, nome_municipio, latitude, longitude, estado, regional)
    SELECT dp.id, dp.codigo_ibge_municipio::INT, dp.municipio,
           dp.latitude::NUMERIC, dp.longitude::NUMERIC, dp.estado, dp.regional
    FROM dados_paciente dp;

    INSERT INTO resultados_testes (paciente_id, data_coleta, data_resultado, criterio_confirmacao,
                                   tipo_teste, fez_teste_rapido, fez_pcr)
    SELECT dp.id,
           NULLIF(dp.data_coleta, 'IGNORADO')::DATE,
           NULLIF(dp.data_resultado, 'IGNORADO')::TIMESTAMP,
           dp.criterio_confirmacao, dp.tipo_teste,
           (dp.fez_teste_rapido = 'SIM'), (dp.fez_pcr = 'SIM')
    FROM dados_paciente dp;

    INSERT INTO notificacoes (paciente_id, municipio_notificacao, codigo_ibge_notificacao,
                              latitude_notificacao, longitude_notificacao, classificacao,
                              origem_esus, origem_sivep, origem_lacen,
                              origem_laboratorio_privado, nom_laboratorio)
    SELECT dp.id, dp.municipio_notificacao, dp.codigo_ibge_municipio_notificacao::INT,
           dp.latitude_notificacao::NUMERIC, dp.longitude_notificacao::NUMERIC, dp.classificacao,
           (dp.origem_esus = 'SIM'), (dp.origem_sivep = 'SIM'), (dp.origem_lacen = 'SIM'),
           (dp.origem_laboratorio_privado = 'SIM'), dp.nom_laboratorio
    FROM dados_paciente dp;

    INSERT INTO internacoes (paciente_id, internado, internado_uti, data_internacao, data_entrada_uti,
                             regional_saude, data_evolucao_caso, data_saida_uti)
    SELECT dp.id, (dp.internacao = 'INTERNADO'), (dp.internacao_uti = 'INTERNADO UTI'),
           NULLIF(dp.data_internacao, 'IGNORADO')::DATE,
           NULLIF(dp.data_entrada_uti, 'IGNORADO')::DATE,
           dp.regional_saude,
           NULLIF(dp.data_evolucao_caso, 'IGNORADO')::DATE,
           NULLIF(dp.data_saida_uti, 'IGNORADO')::DATE
    FROM dados_paciente dp;

    INSERT INTO recuperados (paciente_id, recuperado)
    SELECT dp.id, (dp.recuperados = 'SIM') FROM dados_paciente dp;

    INSERT INTO obito (paciente_id, obito, data_obito)
    SELECT dp.id, (dp.obito = 'SIM'), NULLIF(dp.data_obito, 'IGNORADO')::DATE
    FROM dados_paciente dp;

    -- ------------------------------------------------------------------
    -- 4. ÍNDICES
    -- ------------------------------------------------------------------
    CREATE INDEX idx_localizacao_paciente   ON localizacao(paciente_id);
    CREATE INDEX idx_localizacao_municipio  ON localizacao(nome_municipio);
    CREATE INDEX idx_resultados_paciente    ON resultados_testes(paciente_id);
    CREATE INDEX idx_resultados_data        ON resultados_testes(data_resultado);
    CREATE INDEX idx_notificacoes_paciente  ON notificacoes(paciente_id);
    CREATE INDEX idx_internacoes_paciente   ON internacoes(paciente_id);
    CREATE INDEX idx_recuperados_paciente   ON recuperados(paciente_id);
    CREATE INDEX idx_obito_paciente         ON obito(paciente_id);
    CREATE INDEX idx_pacientes_inicio       ON pacientes(data_inicio_sintomas);

    -- ------------------------------------------------------------------
    -- 5. VALIDAÇÃO DA CARGA: toda tabela precisa ter 1 linha por paciente
    -- ------------------------------------------------------------------
    SELECT count(*) INTO v_staging FROM dados_paciente;

    FOREACH v_tabela IN ARRAY ARRAY['pacientes','localizacao','resultados_testes',
                                    'notificacoes','internacoes','recuperados','obito']
    LOOP
        EXECUTE format('SELECT count(*) FROM %I', v_tabela) INTO v_qtd;
        IF v_qtd <> v_staging THEN
            RAISE EXCEPTION 'Carga inconsistente: % tem % linhas, esperado %', v_tabela, v_qtd, v_staging;
        END IF;
    END LOOP;
    RAISE NOTICE 'Carga validada: % linhas em cada uma das 7 tabelas.', v_staging;

    -- ------------------------------------------------------------------
    -- 6. VIEW: desnormaliza e descriptografa (chave lida da sessão)
    -- ------------------------------------------------------------------
    CREATE VIEW dados_view AS
    SELECT
        p.id                                                                           AS paciente_id,
        p.data_inicio_sintomas,
        pgp_sym_decrypt(p.sintomas_criptografado, current_setting('app.chave_cripto'))::VARCHAR AS sintomas,
        p.comorbidades,
        p.gestante,
        pgp_sym_decrypt(p.sexo_criptografado,     current_setting('app.chave_cripto'))::VARCHAR AS sexo,
        pgp_sym_decrypt(p.idade_criptografado,    current_setting('app.chave_cripto'))::INT     AS idade,
        pgp_sym_decrypt(p.raca_criptografado,     current_setting('app.chave_cripto'))::VARCHAR AS raca,
        pgp_sym_decrypt(p.bairro_criptografado,   current_setting('app.chave_cripto'))::VARCHAR AS bairro,
        l.codigo_ibge, l.nome_municipio, l.latitude, l.longitude, l.estado, l.regional,
        rt.data_coleta, rt.data_resultado, rt.criterio_confirmacao, rt.tipo_teste,
        rt.fez_teste_rapido, rt.fez_pcr,
        n.municipio_notificacao, n.codigo_ibge_notificacao, n.latitude_notificacao,
        n.longitude_notificacao, n.classificacao, n.origem_esus, n.origem_sivep,
        n.origem_lacen, n.origem_laboratorio_privado, n.nom_laboratorio,
        i.internado, i.internado_uti, i.data_internacao, i.data_entrada_uti,
        i.regional_saude, i.data_evolucao_caso, i.data_saida_uti,
        rec.recuperado,
        ob.obito, ob.data_obito
    FROM pacientes p
    JOIN localizacao       l   ON l.paciente_id   = p.id
    JOIN resultados_testes rt  ON rt.paciente_id  = p.id
    JOIN notificacoes      n   ON n.paciente_id   = p.id
    JOIN internacoes       i   ON i.paciente_id   = p.id
    JOIN recuperados       rec ON rec.paciente_id = p.id
    JOIN obito             ob  ON ob.paciente_id  = p.id;

    -- ------------------------------------------------------------------
    -- 7. Remove o staging: ele guarda os dados sensíveis em TEXTO PURO e
    --    anularia a criptografia das tabelas normalizadas.
    -- ------------------------------------------------------------------
    DROP TABLE dados_paciente;

    RETURN QUERY SELECT * FROM dados_view ORDER BY paciente_id;
END
$$ LANGUAGE plpgsql;
