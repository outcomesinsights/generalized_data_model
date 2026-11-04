# generalized_data_model

> Defines the Generalized Data Model (GDM), a common data model for healthcare claims and EHR data, influenced by OMOP/OHDSI.

## Status

- **Active**
- Last meaningful work: 2026-02

## Tech Stack

- Language: Ruby
- Framework: None
- Key dependencies: mdl (markdown linting)

## Purpose

The GDM provides a standardized schema for storing clinical/healthcare data from administrative claims and EHR systems. It defines tables for patients, practitioners, facilities, clinical codes, costs, and related entities. The README.md is the source of truth for the schema definition, which Ruby scripts parse to generate machine-readable formats (YAML, CSV, Sequel migrations).

## Key Entry Points

- `README.md` - The canonical schema definition (tables, columns, types, foreign keys)
- `converter.rb` - Parses README.md to generate schema.csv and schema.yml
- `convert_to_schema.rb` - Parses README.md to generate Sequel migration (schema.rb)
- `lib/gdm_readme.rb` - The README.md parser that converter.rb and `bin/gdm_schema_docs` share (tables, their bullet-line descriptions, column rows)
- `wide.md` - The GDM Wide tables (`observations`, `supplemented_payer_reimbursements`): their SQL, and a column table for each that names the source table and column of each column
- `lib/gdm_wide.rb` - Parses the wide.md tables and SQL select lists, and lists each place where wide.md disagrees with README.md or with its SQL
- `bin/gdm_schema_docs` - Makes `gdm_schema_docs.json` from README.md and wide.md (table and column documentation, format version 2 in `schemas/gdm_schema_docs.schema.json`, a contract with roobetl) and publishes it to `/mnt/samba/data/reference/gdm_documentation/<YYYYmmdd>/<HHMMSS>/`
- `generate_wide_tables.sql` - SQL to create denormalized "observations" table from GDM

## Commands

```bash
# Generate schema artifacts from README.md
bundle exec ruby converter.rb
bundle exec ruby convert_to_schema.rb

# Publish gdm_schema_docs.json and its JSON Schema to samba (refuses when README.md or wide.md differs from HEAD)
just publish-docs

# Lint markdown (README.md and wide.md; `just lint` does both)
bundle exec mdl --style style.rb README.md wide.md
```

## Relationships

- **Depends on**: OMOP/OHDSI vocabulary concepts for foreign keys
- **Feeds into**: ConceptQL, setlr (ETL tooling), downstream healthcare analytics

## Domain Concepts

- **clinical_codes**: Central table storing diagnoses, procedures, drugs, labs (ICD, CPT, NDC, LOINC, etc.)
- **collections**: Groups contexts; represents claims or visits
- **contexts**: Groups clinical_codes; represents claim lines or encounter events
- **observations**: Denormalized wide table joining clinical_codes with related detail tables
