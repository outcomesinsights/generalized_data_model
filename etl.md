# Generalized Data Model ETL Metadata Tables

GDM does not require these tables. roobetl, the ETL engine that loads data into GDM, writes them into each dataset it makes, so most GDM datasets have them. They describe the ETL run: its settings, its formula, the source data, the tests of the output, and the documentation of the source and target tables.

[README.md](README.md) documents the GDM tables. [wide.md](wide.md) documents the GDM Wide tables (`observations` and `supplemented_payer_reimbursements`).

Some tables are empty in a dataset when the ETL formula does not supply the file that fills them. The description of each table says which setting it needs.

<!-- toc -->

- [Summary of the ETL](#summary-of-the-etl)
  - [etl_info](#etl_info)
  - [etl_tables](#etl_tables)
  - [etl_vocabulary_ids](#etl_vocabulary_ids)
  - [etl_information_types](#etl_information_types)
  - [etl_tests](#etl_tests)
- [The ETL formula](#the-etl-formula)
  - [etl_setlr_files](#etl_setlr_files)
  - [etl_setlr_sources](#etl_setlr_sources)
  - [etl_setlr_generators](#etl_setlr_generators)
  - [etl_setlr_mappings](#etl_setlr_mappings)
  - [etl_setlr_target_fields](#etl_setlr_target_fields)
  - [etl_setlr_source_fields](#etl_setlr_source_fields)
- [Lineage](#lineage)
  - [etl_column_uses](#etl_column_uses)
  - [etl_generator_rows](#etl_generator_rows)
- [Source documentation](#source-documentation)
  - [etl_source_tables](#etl_source_tables)
  - [etl_source_columns](#etl_source_columns)
  - [etl_source_values](#etl_source_values)
  - [etl_source_annotations](#etl_source_annotations)
- [Source characteristics](#source-characteristics)
  - [etl_source_characteristics](#etl_source_characteristics)
  - [etl_source_row_counts](#etl_source_row_counts)
- [Target documentation](#target-documentation)
  - [etl_target_tables](#etl_target_tables)
  - [etl_target_columns](#etl_target_columns)

<!-- tocstop -->

## Summary of the ETL

### [etl_info](#etl_info)

- Key and value table for information about the ETL run
- One row for each setting of the ETL formula, after the settings files are merged
- Also has `etl_date` (the date of the run), the SHA-256 of each documentation, notes and characteristics file that the run read, and the GDM commit of the target documentation, and a row that says the run sorted `observations`, when it did

| column | type | description        | foreign key (FK) | required |
| ------ | ---- | ------------------ | ---------------- | -------- |
| key    | text | Name for the value |                  | x        |
| value  | text | Value              |                  |          |

### [etl_tables](#etl_tables)

- Lists all tables ETL'd for the dataset along with row counts, patient counts, and min/max dates
- Gives a sense of what tables are present in the dataset and how large each is

| column        | type   | description                                                        | foreign key (FK) | required |
| ------------- | ------ | ------------------------------------------------------------------ | ---------------- | -------- |
| table_name    | text   | Name of table                                                      |                  | x        |
| n_rows        | bigint | Number of rows in table                                            |                  | x        |
| n_patients    | bigint | Number of unique patients in table. Null when it has no patient_id |                  |          |
| earliest_date | date   | Earliest date found in table                                       |                  |          |
| latest_date   | date   | Latest date found in table                                         |                  |          |

### [etl_vocabulary_ids](#etl_vocabulary_ids)

- Lists all the vocabularies present in [`clinical_codes`](README.md#clinical_codes)`.clinical_code_vocabulary_id`
- Gives a sense of what vocabularies are used in the dataset and how common they are

| column        | type   | description                                                                                                                                       | foreign key (FK)                                                            | required |
| ------------- | ------ | ------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------- | -------- |
| vocabulary_id | text   | Vocabulary ID present                                                                                                                             | [vocabulary](https://ohdsi.github.io/CommonDataModel/cdm54.html#VOCABULARY) | x        |
| source_table  | text   | Source table that gave the vocabulary ID, for example seer_plus. Null when the ETL formula does not set include_debug or the generator is unknown |                                                                             |          |
| source_column | text   | Lower-case source column that gave the vocabulary ID. Null when the ETL formula does not set include_debug or the generator is unknown            |                                                                             |          |
| n_rows        | bigint | Number of occurrences in [clinical_codes](README.md#clinical_codes) for each (vocabulary_id, source_table, source_column)                         |                                                                             | x        |

### [etl_information_types](#etl_information_types)

- Lists all the information types present in [`information_periods`](README.md#information_periods)`.information_type_concept_id`
- Gives a sense of what kinds of information periods the dataset has and how common they are

| column                      | type   | description                                                                   | foreign key (FK)                                                      | required |
| --------------------------- | ------ | ----------------------------------------------------------------------------- | --------------------------------------------------------------------- | -------- |
| information_type_concept_id | bigint | Information type concept ID present                                           | [concept](https://ohdsi.github.io/CommonDataModel/cdm54.html#CONCEPT) | x        |
| information_type            | text   | concept_code of the information type concept                                  |                                                                       |          |
| n_rows                      | bigint | Number of occurrences in [information_periods](README.md#information_periods) |                                                                       | x        |

### [etl_tests](#etl_tests)

- One row for each test that the ETL ran on its output tables
- The tests look for nulls in required columns, duplicate ids, foreign keys with no row to point to, unknown vocabulary IDs, concept IDs that are not in the concept table, low percentages of concept IDs, and dates out of range

| column         | type   | description                                                                                    | foreign key (FK) | required |
| -------------- | ------ | ---------------------------------------------------------------------------------------------- | ---------------- | -------- |
| id             | int    | Number of the test, from 1                                                                     |                  | x        |
| target_table   | text   | GDM table that the test checks                                                                 |                  | x        |
| target_column  | text   | Column that the test checks                                                                    |                  |          |
| description    | text   | What the test checks                                                                           |                  |          |
| total_count    | bigint | Number of rows that the test read                                                              |                  |          |
| bad_count      | bigint | Number of rows that failed the test                                                            |                  |          |
| bad_ids        | text   | Some of the ids of the rows that failed the test                                               |                  |          |
| generator_hist | text   | Number of failed rows for each generator. Null when the ETL formula does not set include_debug |                  |          |

## The ETL formula

The formula is the set of CSV files that tell roobetl how to make GDM from the source tables. These tables hold a copy of each file, so a dataset holds the whole specification that made it.

### [etl_setlr_files](#etl_setlr_files)

- One row for each CSV file of the ETL formula

| column     | type | description                                           | foreign key (FK) | required |
| ---------- | ---- | ----------------------------------------------------- | ---------------- | -------- |
| file       | text | Name of the file without .csv, for example generators |                  | x        |
| table_name | text | Table that holds the rows of the file                 |                  | x        |
| path       | text | Path of the file when the ETL ran                     |                  | x        |
| sha256     | text | SHA-256 of the bytes of the file                      |                  | x        |
| n_rows     | int  | Number of rows in the file, without the header        |                  | x        |

### [etl_setlr_sources](#etl_setlr_sources)

- One row for each row of the formula's sources.csv, which lists the source tables and their files
- Also has one text column for each column of the file, with the name of the column. The columns differ from formula to formula
- Every row is present, disabled rows too. An empty cell is null

| column  | type | description                             | foreign key (FK) | required |
| ------- | ---- | --------------------------------------- | ---------------- | -------- |
| csv_row | int  | Position of the row in the file, from 1 |                  | x        |

### [etl_setlr_generators](#etl_setlr_generators)

- One row for each row of the formula's generators.csv. A generator reads a source table and makes rows of a GDM table
- Also has one text column for each column of the file, with the name of the column. The columns differ from formula to formula
- Every row is present, disabled rows too. An empty cell is null

| column  | type | description                             | foreign key (FK) | required |
| ------- | ---- | --------------------------------------- | ---------------- | -------- |
| csv_row | int  | Position of the row in the file, from 1 |                  | x        |

### [etl_setlr_mappings](#etl_setlr_mappings)

- One row for each row of the formula's mappings.csv. A mapping gives the value of one GDM column for the rows of a generator
- Also has one text column for each column of the file, with the name of the column. The columns differ from formula to formula
- Every row is present, disabled rows too. An empty cell is null

| column  | type | description                             | foreign key (FK) | required |
| ------- | ---- | --------------------------------------- | ---------------- | -------- |
| csv_row | int  | Position of the row in the file, from 1 |                  | x        |

### [etl_setlr_target_fields](#etl_setlr_target_fields)

- One row for each row of the formula's target_fields.csv, which lists the GDM columns that the formula writes into
- Also has one text column for each column of the file, with the name of the column. The columns differ from formula to formula
- Every row is present, disabled rows too. An empty cell is null

| column  | type | description                             | foreign key (FK) | required |
| ------- | ---- | --------------------------------------- | ---------------- | -------- |
| csv_row | int  | Position of the row in the file, from 1 |                  | x        |

### [etl_setlr_source_fields](#etl_setlr_source_fields)

- One row for each row of the formula's source_fields.csv, which lists the columns of the source tables
- Also has one text column for each column of the file, with the name of the column. The columns differ from formula to formula
- Every row is present, disabled rows too. An empty cell is null

| column  | type | description                             | foreign key (FK) | required |
| ------- | ---- | --------------------------------------- | ---------------- | -------- |
| csv_row | int  | Position of the row in the file, from 1 |                  | x        |

## Lineage

These tables show which source columns the ETL reads and how many GDM rows each generator makes.

### [etl_column_uses](#etl_column_uses)

- One row for each use of a source column by the ETL formula
- The role is generator (the column whose values make the GDM rows), value (a column that a mapping reads) or filter (a column that the generator's WHERE condition reads)

| column            | type | description                                                            | foreign key (FK) | required |
| ----------------- | ---- | ---------------------------------------------------------------------- | ---------------- | -------- |
| table_name        | text | Source table                                                           |                  | x        |
| column_name       | text | Source column                                                          |                  | x        |
| role              | text | generator, value or filter                                             |                  | x        |
| target_table      | text | GDM table that the generator makes rows of                             |                  |          |
| target_field      | text | GDM column that the mapping writes. Null for a generator or filter use |                  |          |
| modifier_function | text | Function that the mapping applies to the value                         |                  |          |
| generator_id      | int  | Generator that uses the column                                         |                  |          |

### [etl_generator_rows](#etl_generator_rows)

- One row for each generator of the ETL formula, with the number of GDM rows that it made
- Each GDM table also gets a row with a null generator_id for its rows that no generator made
- GDM Wide tables are not counted, because their rows are copies of rows in other GDM tables

| column        | type   | description                                                                   | foreign key (FK) | required |
| ------------- | ------ | ----------------------------------------------------------------------------- | ---------------- | -------- |
| generator_id  | int    | Generator. Null for the rows that no generator made                           |                  |          |
| source_table  | text   | Source table that the generator reads                                         |                  |          |
| source_column | text   | Source column whose values make the rows                                      |                  |          |
| target_table  | text   | GDM table that the generator makes rows of                                    |                  |          |
| vocabulary_id | text   | Vocabulary ID that the generator gives its rows                               |                  |          |
| where         | text   | WHERE condition of the generator                                              |                  |          |
| n_rows        | bigint | Number of GDM rows made. Null when the ETL formula does not set include_debug |                  |          |

## Source documentation

These tables hold the vendor's documentation of the source tables, as the document_parsers project writes it. They are empty when the formula does not set source_documentation_file. Only the tables that sources.csv names are present. Table and column names are lower case.

### [etl_source_tables](#etl_source_tables)

- One row for each documented source table

| column       | type | description                                                          | foreign key (FK) | required |
| ------------ | ---- | -------------------------------------------------------------------- | ---------------- | -------- |
| table_name   | text | Source table                                                         |                  | x        |
| title        | text | Title of the table in the documentation                              |                  |          |
| description  | text | Description of the table                                             |                  |          |
| grain        | text | What one row of the table is                                         |                  |          |
| years        | text | Years that the table covers                                          |                  |          |
| derived_from | json | Base tables of a derived table. Null for a raw table                 |                  |          |
| caveats      | json | Caveats about the table                                              |                  |          |
| sources      | json | Documents that describe the table, each with title, url and location |                  |          |

### [etl_source_columns](#etl_source_columns)

- One row for each documented column of a source table

| column                | type    | description                                                                                       | foreign key (FK) | required |
| --------------------- | ------- | ------------------------------------------------------------------------------------------------- | ---------------- | -------- |
| table_name            | text    | Source table                                                                                      |                  | x        |
| column_name           | text    | Source column                                                                                     |                  | x        |
| label                 | text    | Label of the column                                                                               |                  |          |
| description           | text    | Description of the column                                                                         |                  |          |
| value_kind            | text    | Kind of values: enumerated, schema_dependent, external_code_system, no_value_list or undocumented |                  |          |
| code_system           | text    | Code system of the values                                                                         |                  |          |
| no_value_list_reason  | text    | Why the documentation lists no values for the column                                              |                  |          |
| license_note          | text    | Note about the license of the values                                                              |                  |          |
| source_title          | text    | Title of the document that describes the column                                                   |                  |          |
| source_url            | text    | URL of the document that describes the column                                                     |                  |          |
| source_location       | text    | Place in the document that describes the column                                                   |                  |          |
| inherited_from_table  | text    | For a column of a derived table, the base table whose column it repeats                           |                  |          |
| inherited_from_column | text    | For a column of a derived table, the base table column that it repeats                            |                  |          |
| read_by_formula       | boolean | True when [etl_column_uses](#etl_column_uses) has the column                                      |                  |          |

### [etl_source_values](#etl_source_values)

- One row for each documented value of a source column, in the order of the documentation

| column         | type | description                                                                                          | foreign key (FK) | required |
| -------------- | ---- | ---------------------------------------------------------------------------------------------------- | ---------------- | -------- |
| table_name     | text | Source table                                                                                         |                  | x        |
| column_name    | text | Source column                                                                                        |                  | x        |
| value_position | int  | Position of the value in the documentation, from 1                                                   |                  | x        |
| code           | text | Code as the documentation gives it                                                                   |                  |          |
| meaning        | text | Meaning of the value                                                                                 |                  |          |
| match          | text | exact (code equals the data value), range (code is lo-hi) or part (code describes part of the value) |                  |          |
| note           | text | Note about the value                                                                                 |                  |          |
| schema         | text | For a schema_dependent column, the schema that the value belongs to                                  |                  |          |
| schema_name    | text | For a schema_dependent column, the name of that schema                                               |                  |          |
| valid_from     | text | First date or year when the value is valid                                                           |                  |          |
| valid_to       | text | Last date or year when the value is valid                                                            |                  |          |

### [etl_source_annotations](#etl_source_annotations)

- One row for each annotation (a correction or a discovery) on a source table or column
- etl_handling is the note in the formula's etl_notes.yaml that says what the ETL does about the annotation

| column           | type | description                                                               | foreign key (FK) | required |
| ---------------- | ---- | ------------------------------------------------------------------------- | ---------------- | -------- |
| annotation_id    | text | ID of the annotation                                                      |                  | x        |
| table_name       | text | Source table                                                              |                  | x        |
| column_name      | text | Source column. Null for an annotation on the table                        |                  |          |
| kind             | text | correction or discovery                                                   |                  |          |
| report_to_vendor | text | Whether to report the annotation to the vendor: no, maybe, not_yet or yes |                  |          |
| text             | text | Text of the annotation                                                    |                  |          |
| sources          | json | Documents that support the annotation                                     |                  |          |
| counts           | json | Counts of rows that support the annotation                                |                  |          |
| etl_handling     | text | What the ETL does about the annotation                                    |                  |          |

## Source characteristics

These tables hold summarb's profile of the source tables that the ETL read. They are empty when the formula does not set source_characteristics_file. Every table of sources.csv is present. Table and column names are lower case.

### [etl_source_characteristics](#etl_source_characteristics)

- One row for each column of each source table, with summarb's statistics
- A statistic that summarb does not give for a column is null. Dates, numbers and text each get some of them

| column           | type    | description                                                  | foreign key (FK) | required |
| ---------------- | ------- | ------------------------------------------------------------ | ---------------- | -------- |
| table_name       | text    | Source table                                                 |                  | x        |
| column_name      | text    | Source column                                                |                  | x        |
| data_type        | text    | Data type of the column                                      |                  |          |
| num_rows         | bigint  | Number of rows in the table                                  |                  |          |
| num_null         | bigint  | Number of null values                                        |                  |          |
| percent_null     | float   | Percentage of null values                                    |                  |          |
| min_date         | date    | Earliest date                                                |                  |          |
| med_date         | date    | Median date                                                  |                  |          |
| max_date         | date    | Latest date                                                  |                  |          |
| non_zero         | bigint  | Number of values that are not zero                           |                  |          |
| mean             | float   | Mean                                                         |                  |          |
| stddev           | float   | Standard deviation                                           |                  |          |
| variance         | float   | Variance                                                     |                  |          |
| p0               | float   | Minimum                                                      |                  |          |
| p25              | float   | 25th percentile                                              |                  |          |
| p50              | float   | Median                                                       |                  |          |
| p75              | float   | 75th percentile                                              |                  |          |
| p100             | float   | Maximum                                                      |                  |          |
| min_len          | int     | Shortest length of a text value                              |                  |          |
| max_len          | int     | Longest length of a text value                               |                  |          |
| num_empty        | bigint  | Number of empty text values                                  |                  |          |
| num_unique       | bigint  | Number of different values                                   |                  |          |
| length_histogram | json    | Number of text values of each length                         |                  |          |
| top_ten          | json    | The ten most frequent values and their counts                |                  |          |
| bottom_ten       | json    | The ten least frequent values and their counts               |                  |          |
| characteristics  | json    | All of summarb's statistics for the column                   |                  |          |
| read_by_formula  | boolean | True when [etl_column_uses](#etl_column_uses) has the column |                  |          |

### [etl_source_row_counts](#etl_source_row_counts)

- One row for each source table, with two counts of its rows
- The ETL stops when the two counts differ, so a dataset never has the characteristics of other data

| column         | type   | description                                     | foreign key (FK) | required |
| -------------- | ------ | ----------------------------------------------- | ---------------- | -------- |
| table_name     | text   | Source table                                    |                  | x        |
| summarb_n_rows | bigint | Number of rows that summarb counted             |                  |          |
| etl_n_rows     | bigint | Number of rows that the ETL counted when it ran |                  |          |

## Target documentation

These tables hold GDM's documentation of the GDM tables, from the gdm_schema_docs.json file that this repository publishes, next to the formula's own target_fields.csv. They are empty when the formula does not set target_documentation_file.

### [etl_target_tables](#etl_target_tables)

- One row for each table of GDM or of the formula's target_fields.csv

| column           | type    | description                                                 | foreign key (FK) | required |
| ---------------- | ------- | ----------------------------------------------------------- | ---------------- | -------- |
| table_name       | text    | GDM table                                                   |                  | x        |
| description      | text    | GDM's description of the table, as markdown                 |                  |          |
| gdm_document     | text    | File that documents the table: README.md, wide.md or etl.md |                  |          |
| in_gdm           | boolean | True when GDM documents the table                           |                  |          |
| in_target_fields | boolean | True when target_fields.csv has the table                   |                  |          |

### [etl_target_columns](#etl_target_columns)

- One row for each column of GDM or of the formula's target_fields.csv
- The columns whose names start with `gdm_` come from GDM, and the others come from target_fields.csv

| column                  | type    | description                                                     | foreign key (FK) | required |
| ----------------------- | ------- | --------------------------------------------------------------- | ---------------- | -------- |
| table_name              | text    | GDM table                                                       |                  | x        |
| column_name             | text    | GDM column                                                      |                  | x        |
| gdm_type                | text    | GDM's type of the column                                        |                  |          |
| gdm_description         | text    | GDM's description of the column                                 |                  |          |
| gdm_foreign_key         | text    | Table that GDM says the column refers to                        |                  |          |
| gdm_required            | boolean | True when GDM says the column is required                       |                  |          |
| gdm_source_table        | text    | For a GDM Wide column, the GDM table that the value comes from  |                  |          |
| gdm_source_column       | text    | For a GDM Wide column, the GDM column that the value comes from |                  |          |
| data_type               | text    | Type of the column in target_fields.csv                         |                  |          |
| documentation           | text    | Description of the column in target_fields.csv                  |                  |          |
| is_required             | text    | Required cell of the column in target_fields.csv                |                  |          |
| foreign_key_table_name  | text    | Foreign key table of the column in target_fields.csv            |                  |          |
| foreign_key_column_name | text    | Foreign key column of the column in target_fields.csv           |                  |          |
| in_gdm                  | boolean | True when GDM documents the column                              |                  |          |
| in_target_fields        | boolean | True when target_fields.csv has the column                      |                  |          |
| written_by_formula      | boolean | True when a mapping of the formula writes the column            |                  |          |
