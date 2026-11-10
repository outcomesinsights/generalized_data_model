---
id: generalized-data-model-duy
title: Move the ETL metadata tables to etl.md and limit the schema artifacts to the core GDM tables
status: resolved
type: decision
created_at: 2026-11-10T16:52:20.182038+00:00
updated_at: 2026-11-10T17:00:34.264046+00:00
resolved_at: 2026-11-10T17:00:34.264037+00:00
resolution: Shipped in 2c4bef5 (beads generalized_data_model-ubf and generalized_data_model-jh1). etl.md documents 21 tables. A check against roobetl 317f1ef found the same 21 names, and the same columns and types for the 10 tables that roobetl declares in type constants. roobetl must accept format version 3 before a formula reads a version 3 file. That work was handed to roobetl.
tags:
  - etl-metadata
  - artifacts
  - docs
---

## Question

README.md documents ETL metadata tables (`etl_*`) beside the core GDM tables. They are not required for GDM, but every roobetl dataset ships them. Should they move to a separate file, like the GDM Wide tables in wide.md? Which artifacts should include them?

## Findings (2026-11-10, GDM 10ca380, roobetl 317f1ef)

- README.md documents 4 ETL tables: etl_info, etl_information_types, etl_tables, etl_vocabulary_ids.
- roobetl exports 21 ETL tables (`lib/roobetl/export.rb` `target_table_names`). The README lacks 17: etl_tests; etl_setlr_files and etl_setlr\_{sources,generators,mappings,target_fields,source_fields}; etl_column_uses and etl_generator_rows; etl_source_tables, etl_source_columns, etl_source_values, etl_source_annotations; etl_source_characteristics and etl_source_row_counts; etl_target_tables and etl_target_columns.
- etl_information_types in roobetl has an information_type_concept_id column that the README does not list.
- The etl_info text says "arguments used during a setlr run". The setlr engine is retired. roobetl writes the formula settings, etl_date, and documentation checksums.
- schema.csv, schema.yml, schema_arrayed.yml and schema.rb come from README.md only. They have the 15 core tables and the 4 ETL tables, and not the 2 GDM Wide tables.
- gdm_schema_docs.json (format version 2) has README.md and wide.md tables: 21 tables. Its `document` enum allows only README.md and wide.md.
- No code reads schema.csv. roobetl formulas copy it by hand into target_fields.csv. The 2026 formulas have no etl\_ rows there.
- roobetl reads gdm_schema_docs.json from the per-formula setting target_documentation_file and accepts only format version 2 (`lib/roobetl/target_documentation.rb` FORMAT_VERSION).

## Decision (Ryan, 2026-11-10)

Ryan accepted the whole recommendation:

1. Move the ETL metadata tables out of README.md into a new file, etl.md, as wide.md is for the GDM Wide tables. Document all 21 tables that roobetl exports, with the columns that roobetl writes. Fix etl_information_types and the etl_info text.
2. Put the etl.md tables in gdm_schema_docs.json with `"document": "etl.md"`. This needs format version 3 (a new etl_sha256 source key and a new document value). roobetl fills etl_target_tables from this file, so the 17 tables get documentation in each dataset.
3. Limit schema.csv, schema.yml, schema_arrayed.yml and schema.rb to the core GDM tables. They describe the tables that a formula maps data into. A formula never writes a GDM Wide table or an ETL table, because roobetl calculates them.

Rejected alternative: roobetl owns the documentation of its ETL tables. GDM keeps it because every GDM dataset ships the tables.

## Consequences

- roobetl must accept format version 3 before a formula points target_documentation_file at a version 3 file. That work belongs to roobetl.
- A formula that still points at a version 2 file keeps working.
