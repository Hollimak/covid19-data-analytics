# 🦠 COVID-19 Santa Catarina — ETL em PostgreSQL + Dashboard Power BI

Projeto iniciado como trabalho final da disciplina de Banco de Dados (IFMS – Campus Três Lagoas, 2023) e **revisado em 2026**: corrigi um bug de integridade na carga, tirei a chave de criptografia do código, tipei os dados, criei consultas analíticas e um dashboard em Power BI.

**Tecnologias:** PostgreSQL 16 · PL/pgSQL · pgcrypto · SQL analítico (CTEs, funções de janela) · Power BI (DAX, modelo estrela)

![Dashboard](docs/dashboard.png)
<!-- Adicione o print do dashboard em docs/dashboard.png -->

---

## 📦 Dados

- **Fonte:** casos confirmados de COVID-19 em Santa Catarina, dados abertos anonimizados (padrão Open Knowledge Foundation Brasil).
- **Volume:** 3.644 registros × 41 colunas, de mar/2020 a nov/2023.
- ⚠️ **É uma amostra**: 91% dos registros são homens e 85% têm 20–39 anos; há apenas 11 óbitos e 83 internações. Os números servem para demonstrar a técnica e não representam a epidemia no estado.

## 🎯 O que o projeto faz

A função `funcao_dados(chave, arquivo)` executa todo o pipeline em uma chamada:

1. **Importa** o CSV (`COPY`) para uma tabela de *staging* e limpa os `NULL`/vazios que vêm misturados no arquivo;
2. **Normaliza** em 7 tabelas com tipos corretos (`DATE`, `INT`, `BOOLEAN`, `NUMERIC`) e chaves estrangeiras;
3. **Criptografa** sexo, idade, raça, bairro e sintomas com `pgcrypto` já na inserção;
4. **Cria índices** nas chaves estrangeiras e colunas de data/município;
5. **Valida a carga**: aborta se qualquer tabela tiver contagem de linhas diferente da origem;
6. **Cria a view** `dados_view`, que desnormaliza e descriptografa;
7. **Apaga o staging** (ele guardaria os dados sensíveis em texto puro) e retorna a view.

```sql
SELECT * FROM funcao_dados('minha_chave_secreta');                          -- caminho padrão /dados/dadoscovid.csv
SELECT * FROM funcao_dados('minha_chave_secreta', '/outro/caminho.csv');
```

Para consultar a view depois, informe a chave na sessão:

```sql
SET app.chave_cripto = 'minha_chave_secreta';
SELECT * FROM dados_view LIMIT 10;
```

## 🗂️ Modelo de dados

`pacientes` (central) + 6 tabelas ligadas por `paciente_id`:

`localizacao` · `resultados_testes` · `notificacoes` · `internacoes` · `recuperados` · `obito`

📐 Diagrama: [`docs/modelo_fisico.png`](docs/modelo_fisico.png)

## 🐛 Bug encontrado e corrigido (v1 → v2)

Na primeira versão, `pacientes` era carregada com `SELECT DISTINCT` e as demais tabelas faziam `JOIN ... ON p.id = dp.id`. Só que o `DISTINCT`:

- descartava **21 linhas** (3.623 pacientes para 3.644 registros); e
- **reordenava** as linhas, gerando novos IDs.

Ao rodar a v1 e comparar com o CSV, **3.621 dos 3.623 pacientes** estavam ligados a localização, testes e óbito de outra pessoa. A v2 preserva o ID de origem, não usa `DISTINCT` e valida as contagens. Conferi o resultado comparando linha a linha com o CSV (sexo, idade, raça, município, código IBGE, tipo de teste, sintomas, óbito, recuperação, internação e datas): **0 divergências em 3.644 linhas**.

## 🔧 Outras melhorias da v2

| Antes (v1) | Agora (v2) |
|---|---|
| Chave `'1567'` escrita no script e no relatório | Chave por parâmetro; guardada só na sessão (`app.chave_cripto`) |
| Datas, idade e flags como `VARCHAR` | `DATE`, `INT`, `BOOLEAN`, `NUMERIC` |
| Texto literal `NULL` e `IGNORADO` carregados como dado | Tratados como `NULL` na carga |
| Tabela de staging em texto puro permanecia no banco | Removida ao final |
| Sem índices | Índices em FKs, datas e município |
| Sem validação | Carga aborta se as contagens divergirem |
| `internacao`, `internacao_uti` e código IBGE de notificação eram perdidos | Preservados no modelo |

## 📊 Análises (`sql/Consultas_analiticas.sql`)

Top municípios com participação no total · evolução mensal com variação, **média móvel** e acumulado (`LAG`, janelas) · perfil por faixa etária e sexo · **ranking por regional** (`ROW_NUMBER ... PARTITION BY`) · mediana e P90 de dias entre sintomas e resultado (`PERCENTILE_CONT`) · mix de exames · tempo de UTI e desfecho.

Alguns achados: Joinville e Blumenau concentram ~16% dos casos; o pico foi em **jan/2022 (667 casos)**, mais que o dobro de qualquer outro mês; a mediana entre sintomas e resultado é de 3–4 dias; 35% dos casos não têm exame informado.

## 📈 Dashboard (Power BI)

Modelo estrela com `fato_casos` e `dim_municipio` (exportados por `sql/Exportar_para_PowerBI.sql`) mais uma `dim_calendario` em DAX. Medidas: total, internação, óbitos, variação mensal, média móvel de 3 meses, acumulado e mediana de dias. Passo a passo e fórmulas em [`docs/Guia_PowerBI.md`](docs/Guia_PowerBI.md).

Para minimizar dados pessoais, `bairro` e `sintomas` **não** são exportados para o dashboard.

## ▶️ Como executar

**Requisitos:** PostgreSQL 12+ com permissão para `CREATE EXTENSION pgcrypto` e para ler o CSV via `COPY` (superusuário ou `pg_read_server_files`).

```bash
psql -d meu_banco -f sql/Script_covid.sql                      # cria a função
psql -d meu_banco -c "SELECT * FROM funcao_dados('sua_chave');"
psql -d meu_banco -f sql/Consultas_analiticas.sql              # (antes: SET app.chave_cripto = 'sua_chave';)
```

## 📁 Estrutura

```
├── sql/
│   ├── Script_covid.sql             # função de ETL (v2)
│   ├── Consultas_analiticas.sql
│   └── Exportar_para_PowerBI.sql
├── data/
│   └── dadoscovid.csv
├── powerbi/
│   ├── fato_casos.csv
│   ├── dim_municipio.csv
│   └── covid_sc.pbix                # dashboard
├── docs/
│   ├── Guia_PowerBI.md
│   ├── Relatorio_tecnico.pdf        # relatório original (v1, 2023)
│   ├── modelo_fisico.png
│   └── dashboard.png
└── README.md
```

> O relatório técnico em PDF documenta a versão acadêmica original (v1). O histórico do Git mostra a evolução até a v2.

## 🧠 O que pratiquei

Modelagem e normalização a partir de CSV · carga em massa e limpeza de dados · integridade referencial · criptografia com pgcrypto · PL/pgSQL (`RETURNS TABLE`, SQL dinâmico, validação com `RAISE EXCEPTION`) · SQL analítico com CTEs e funções de janela · modelo estrela e DAX · depuração e prova de correção de um bug de integridade.

## 🚀 Próximos passos

- Orquestrar a carga com Python/Airflow e rodar o banco em Docker;
- Carga incremental em vez de recriar as tabelas a cada execução;
- Criptografia assimétrica ou gerenciamento de chaves (cofre de segredos) em vez de chave simétrica por sessão.

## 👤 Autor

**Nicolas Vinicius Nogueira Alves** — Engenharia da Computação (IFMS) · Pós-graduação em Engenharia de Dados (PUC Minas)
[LinkedIn](https://linkedin.com/in/nicolasviniciusnogueira/) · nicolasnogueira98@gmail.com
