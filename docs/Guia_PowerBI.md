# Guia — Dashboard COVID-19 SC no Power BI

Arquivos usados (pasta `powerbi/`):

| Arquivo | Linhas | Papel |
|---|---|---|
| `fato_casos.csv` | 3.644 | Fato: 1 linha por caso confirmado |
| `dim_municipio.csv` | 247 | Dimensão: município, regional, latitude, longitude |

> Requer o **Power BI Desktop** (gratuito, só Windows). Se você usa Linux/Mac, rode o Desktop em uma VM Windows ou use o Power BI Service (web) para a parte de visuais; a modelagem DAX é a mesma.

---

## 1. Importar os dados

1. **Obter dados → Texto/CSV** → selecione `fato_casos.csv` → **Transformar dados**.
2. No Power Query confira os tipos:
   - `data_inicio_sintomas`, `data_resultado` → **Data**
   - `idade`, `fez_pcr`, `fez_teste_rapido`, `internado`, `internado_uti`, `obito`, `recuperado`, `dias_sintoma_ate_resultado`, `codigo_ibge` → **Número inteiro**
   - Demais colunas → **Texto**
3. Repita para `dim_municipio.csv`: `latitude` e `longitude` → **Número decimal**; e em **Categoria de dados** (aba *Ferramentas de coluna*) marque `latitude` como **Latitude** e `longitude` como **Longitude**.
4. **Fechar e aplicar**.

## 2. Tabela de calendário (DAX)

**Modelagem → Nova tabela:**

```DAX
dim_calendario =
ADDCOLUMNS (
    CALENDAR ( DATE ( 2020, 3, 1 ), DATE ( 2023, 12, 31 ) ),
    "Ano", YEAR ( [Date] ),
    "MesNum", MONTH ( [Date] ),
    "Mês", FORMAT ( [Date], "mmm" ),
    "AnoMes", FORMAT ( [Date], "yyyy-mm" )
)
```

Depois: clique com o botão direito na tabela → **Marcar como tabela de datas** (coluna `Date`). Selecione a coluna `Mês` → *Classificar por coluna* → `MesNum`.

## 3. Modelo (esquema estrela)

Em **Exibição de modelo**, crie os relacionamentos (todos *um para muitos*, filtro em direção única):

```
dim_municipio[codigo_ibge]  1 ──► *  fato_casos[codigo_ibge]
dim_calendario[Date]        1 ──► *  fato_casos[data_inicio_sintomas]   (ativo)
```

## 4. Medidas (DAX)

Crie uma tabela vazia só para guardar as medidas (**Inserir dados** → nomeie `_Medidas`) e adicione:

```DAX
Total Casos = COUNTROWS ( fato_casos )

Internados = SUM ( fato_casos[internado] )

Em UTI = SUM ( fato_casos[internado_uti] )

Óbitos = SUM ( fato_casos[obito] )

% Internação = DIVIDE ( [Internados], [Total Casos] )

Casos Mês Anterior =
CALCULATE ( [Total Casos], DATEADD ( dim_calendario[Date], -1, MONTH ) )

Variação % Mês =
DIVIDE ( [Total Casos] - [Casos Mês Anterior], [Casos Mês Anterior] )

Média Móvel 3M =
VAR Periodo =
    DATESINPERIOD ( dim_calendario[Date], MAX ( dim_calendario[Date] ), -3, MONTH )
RETURN
    DIVIDE ( CALCULATE ( [Total Casos], Periodo ), 3 )

Casos Acumulados =
CALCULATE (
    [Total Casos],
    FILTER ( ALL ( dim_calendario[Date] ), dim_calendario[Date] <= MAX ( dim_calendario[Date] ) )
)

Mediana Dias até Resultado =
MEDIANX (
    FILTER (
        fato_casos,
        fato_casos[dias_sintoma_ate_resultado] >= 0
            && fato_casos[dias_sintoma_ate_resultado] <= 30
    ),
    fato_casos[dias_sintoma_ate_resultado]
)
```

> A medida `Mediana Dias até Resultado` ignora resultados anteriores ao início dos sintomas (217 casos, erro de registro na fonte) e valores acima de 30 dias (outliers). **Escreva isso no rodapé do dashboard**: mostra critério.

## 5. Layout sugerido

### Página 1 — Visão geral

| Posição | Visual | Campos |
|---|---|---|
| Topo (5 cartões) | Cartão | `Total Casos`, `Internados`, `Em UTI`, `Óbitos`, `Mediana Dias até Resultado` |
| Centro-esquerda | Colunas + linha | Eixo: `dim_calendario[AnoMes]` · Colunas: `Total Casos` · Linha: `Média Móvel 3M` |
| Centro-direita | Mapa de bolhas | Latitude/Longitude: `dim_municipio` · Tamanho: `Total Casos` · Dica: `municipio`, `regional` |
| Inferior-esquerda | Barras horizontais | Eixo: `dim_municipio[municipio]` · Valor: `Total Casos` · Filtro: **N principais = 10** |
| Inferior-direita | Rosca ou barras | Legenda: `fato_casos[tipo_teste]` · Valor: `Total Casos` |
| Lateral | Segmentações | `dim_calendario[Ano]`, `dim_municipio[regional]`, `fato_casos[faixa_etaria]` |

### Página 2 — Perfil e internações

- Colunas empilhadas: `faixa_etaria` × `sexo` (valor: `Total Casos`)
- Barras: `% Internação` por `faixa_etaria`
- Matriz: `regional` nas linhas; `Total Casos`, `Internados`, `Em UTI`, `Óbitos` nas colunas
- Linha: `Casos Acumulados` ao longo de `AnoMes`

> **Mapa:** se o visual aparecer bloqueado, vá em *Arquivo → Opções → Segurança* e habilite visuais de mapa e Mapa de preenchimento.

## 6. O que o dashboard mostra (para contar na entrevista)

Resultados que conferi com SQL na mesma base (use como "gabarito" do seu dashboard):

- **Joinville (296) e Blumenau (290)** concentram ~16% dos casos; as sete maiores cidades somam cerca de 35%.
- **Pico em janeiro/2022 com 667 casos**, mais que o dobro de qualquer outro mês; coincide com a onda da variante Ômicron no país.
- **Mediana de 3–4 dias** entre sintomas e resultado; o RT-PCR tem cauda um pouco mais longa (p90 de 14 dias contra 12 do teste rápido).
- **35% dos casos não têm exame informado** (nem PCR nem teste rápido), problema de qualidade de dado que vale destacar.

## 7. ⚠️ Avisos obrigatórios no dashboard

Coloque uma caixa de texto na página 1 com estas ressalvas — elas mostram maturidade analítica:

1. **Esta base é uma amostra, não o total de casos de SC.** 91% dos registros são homens e 85% têm entre 20 e 39 anos, o que não reflete a população. **Não tire conclusões sobre letalidade ou diferenças entre sexos.**
2. Apenas 11 óbitos e 83 internações: taxas calculadas sobre esses números são instáveis.
3. Há 217 casos com data de resultado anterior ao início dos sintomas e 1.113 sem data de coleta; a mediana de dias descarta essas inconsistências.
4. Fonte: dados abertos anonimizados de casos confirmados de COVID-19 em Santa Catarina (OKBR). Dados até nov/2023.

## 8. Publicar

1. Salve o `.pbix` na pasta `powerbi/` do repositório (confira se o tamanho é razoável; este projeto é pequeno).
2. **Arquivo → Exportar → PDF** e tire um print da página 1 como `docs/dashboard.png` para o README.
3. (Opcional) **Publicar** no Power BI Service e colocar o link no README. Contas pessoais não conseguem compartilhar publicamente com facilidade, então o print e o PDF são o plano B.
