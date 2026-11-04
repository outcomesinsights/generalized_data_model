require_relative "test_helper"
require_relative "../lib/gdm_schema_docs"
require "tmpdir"
require "fileutils"

class GdmSchemaDocsTest < Minitest::Test
  README = File.expand_path("../README.md", __dir__)
  WIDE = File.expand_path("../wide.md", __dir__)
  COMMIT = "0123456789abcdef0123456789abcdef01234567".freeze

  def doc
    @doc ||= GdmSchemaDocs.build(File.read(README, encoding: "UTF-8"), File.read(WIDE, encoding: "UTF-8"), commit: COMMIT)
  end

  def table(name)
    doc["tables"].find { |t| t["table"] == name } or flunk "no table #{name}"
  end

  def column(table_name, column_name)
    table(table_name)["columns"].find { |c| c["column"] == column_name } or flunk "no column #{table_name}.#{column_name}"
  end

  # --- the real README.md ---

  def test_top_level_keys_and_stamp
    assert_equal %w[format format_version source tables], doc.keys
    assert_equal "gdm-schema-docs", doc["format"]
    assert_equal 2, doc["format_version"]
    assert_equal({ "commit" => COMMIT, "readme_sha256" => Digest::SHA256.file(README).hexdigest,
                   "wide_sha256" => Digest::SHA256.file(WIDE).hexdigest }, doc["source"])
  end

  def tables_of(document)
    doc["tables"].select { |t| t["document"] == document }
  end

  # The table names and their order, read from the headings without the parser: the README
  # tables, then the wide tables (the wide.md headings that are links, not the version headings).
  def test_every_table_in_document_order
    readme = File.readlines(README).grep(/^### /).map { |l| GdmHelpers.extract(l) }
    wide = File.readlines(WIDE).grep(/^### \[/).map { |l| GdmHelpers.extract(l) }
    assert_equal readme + wide, doc["tables"].map { |t| t["table"] }
    assert_equal readme, tables_of("README.md").map { |t| t["table"] }
    assert_includes readme, "etl_vocabulary_ids"
    assert_equal 19, readme.length
    assert_equal %w[observations supplemented_payer_reimbursements], wide
  end

  # The number of column rows of a document, counted without the parser: table lines that are
  # neither the header row nor the separator.
  def row_count(path)
    File.readlines(path).grep(/^\|/).reject { |l| l =~ /^\|\s*column\s*\|/ || l =~ /-{4,}/ }.length
  end

  def test_every_column
    assert_equal row_count(README), tables_of("README.md").sum { |t| t["columns"].length }
    assert_equal row_count(WIDE), tables_of("wide.md").sum { |t| t["columns"].length }
  end

  def test_every_key_always_present
    doc["tables"].each do |t|
      assert_equal %w[table document description columns], t.keys
      t["columns"].each do |c|
        assert_equal %w[column type description foreign_key required source_table source_column], c.keys
        assert_includes [true, false], c["required"]
      end
    end
  end

  def test_readme_columns_have_no_source
    tables_of("README.md").flat_map { |t| t["columns"] }.each do |c|
      assert_nil c["source_table"], c["column"]
      assert_nil c["source_column"], c["column"]
    end
  end

  def test_observations
    observations = table("observations")
    assert_equal "wide.md", observations["document"]
    assert_match(/\A- One row for each \[clinical_codes\]\(README.md#clinical_codes\) record\n/, observations["description"])
    assert_equal 53, observations["columns"].length
    assert_equal({ "column" => "id", "type" => "bigint", "description" => "Surrogate key for record",
                   "foreign_key" => "clinical_codes", "required" => true, "source_table" => "clinical_codes", "source_column" => "id" },
                 column("observations", "id"))
    assert_equal({ "column" => "context_start_date", "type" => "date", "description" => "Start date of the context (yyyy-mm-dd)",
                   "foreign_key" => nil, "required" => false, "source_table" => "contexts", "source_column" => "start_date" },
                 column("observations", "context_start_date"))
    assert_equal ["concept", true, "clinical_codes", "clinical_code_concept_id"],
                 column("observations", "clinical_code_concept_id").values_at("foreign_key", "required", "source_table", "source_column")
    assert_equal ["facilities", false, "collections", "facility_id"],
                 column("observations", "collection_facility_id").values_at("foreign_key", "required", "source_table", "source_column")
    assert_equal ["date", false, "admission_details", "discharge_date"],
                 column("observations", "admit_discharge_date").values_at("type", "required", "source_table", "source_column")
  end

  def test_supplemented_payer_reimbursements
    spr = table("supplemented_payer_reimbursements")
    assert_equal "wide.md", spr["document"]
    readme_columns = table("payer_reimbursements")["columns"].map { |c| c["column"] }
    assert_equal readme_columns + %w[collection_id clinical_code_concept_id clinical_code_source_value clinical_code_vocabulary_id
                                     start_date end_date source_type_concept_id record_type_concept_id],
                 spr["columns"].map { |c| c["column"] }
    assert_equal ["bigint", false, "payer_reimbursements", "id"],
                 column("supplemented_payer_reimbursements", "id").values_at("type", "required", "source_table", "source_column")
    assert_equal ["information_periods", "payer_reimbursements"],
                 column("supplemented_payer_reimbursements", "information_period_id").values_at("foreign_key", "source_table")
    assert_equal ["collections", false, "clinical_codes", "collection_id"],
                 column("supplemented_payer_reimbursements", "collection_id").values_at("foreign_key", "required", "source_table", "source_column")
    assert_equal [true, "payer_reimbursements"],
                 column("supplemented_payer_reimbursements", "patient_id").values_at("required", "source_table")
  end

  def test_patients
    patients = table("patients")
    assert_equal [
      "- Demographic information about the [patients](#patients) in the data",
      "- The column for _practitioner_id_ is intended for situations where there is a defined primary care practitioner (e.g., HMO or CPRD data)"
    ].join("\n"), patients["description"]
    assert_equal %w[id gender_concept_id birth_date race_concept_id ethnicity_concept_id address_id
                    practitioner_id patient_id_source_value], patients["columns"].map { |c| c["column"] }
    assert_equal({ "column" => "id", "type" => "serial", "description" => "Surrogate key for record",
                   "foreign_key" => nil, "required" => true, "source_table" => nil, "source_column" => nil },
                 column("patients", "id"))
    gender = column("patients", "gender_concept_id")
    assert_equal ["bigint", "concept", false], gender.values_at("type", "foreign_key", "required")
    assert_equal "FK reference to the [concept](https://ohdsi.github.io/CommonDataModel/cdm54.html#CONCEPT) table for the unique gender of the patient",
                 gender["description"]
    assert_equal ["practitioners", false], column("patients", "practitioner_id").values_at("foreign_key", "required")
    assert_equal ["addresses", false], column("patients", "address_id").values_at("foreign_key", "required")
    assert_equal ["text", nil, true], column("patients", "patient_id_source_value").values_at("type", "foreign_key", "required")
  end

  def test_clinical_codes
    description = table("clinical_codes")["description"].split("\n")
    assert_equal 4, description.length
    assert description.all? { |l| l.start_with?("- ") }
    assert_match(/\A- Stores clinical codes from all types of records/, description.first)
    assert_equal ["collections", true], column("clinical_codes", "collection_id").values_at("foreign_key", "required")
    assert_equal ["concept", true], column("clinical_codes", "clinical_code_concept_id").values_at("foreign_key", "required")
    assert_equal ["int", nil, false], column("clinical_codes", "seq_num").values_at("type", "foreign_key", "required")
    assert_equal ["vocabulary", true], column("clinical_codes", "clinical_code_vocabulary_id").values_at("foreign_key", "required")
    assert_equal ["measurement_details", false], column("clinical_codes", "measurement_detail_id").values_at("foreign_key", "required")
    assert_equal 14, table("clinical_codes")["columns"].length
  end

  def test_nested_bullets_are_verbatim
    assert_includes table("collections")["description"].split("\n"),
                    "  - Use claim from and thru date for start and end date, if available"
  end

  def test_contexts_practitioners_name_from_its_heading
    assert_equal "contexts_practitioners", table("contexts_practitioners")["table"]
  end

  # --- the schema ---

  def test_readme_document_validates
    assert_empty GdmSchemaDocs.validation_errors(JSON.parse(GdmSchemaDocs.to_json(doc)))
  end

  def test_schema_rejects_a_missing_key
    bad = JSON.parse(GdmSchemaDocs.to_json(doc))
    bad["tables"][0]["columns"][0].delete("foreign_key")
    refute_empty GdmSchemaDocs.validation_errors(bad)
  end

  def test_schema_rejects_a_readme_column_with_a_source
    bad = JSON.parse(GdmSchemaDocs.to_json(doc))
    bad["tables"][0]["columns"][0]["source_table"] = "patients"
    refute_empty GdmSchemaDocs.validation_errors(bad)
  end

  def test_schema_rejects_a_wide_column_without_a_source
    bad = JSON.parse(GdmSchemaDocs.to_json(doc))
    bad["tables"].find { |t| t["document"] == "wide.md" }["columns"][0]["source_column"] = nil
    refute_empty GdmSchemaDocs.validation_errors(bad)
  end

  def test_schema_rejects_an_unknown_document
    bad = JSON.parse(GdmSchemaDocs.to_json(doc))
    bad["tables"][0]["document"] = "other.md"
    refute_empty GdmSchemaDocs.validation_errors(bad)
  end

  def test_schema_rejects_a_missing_wide_sha256
    bad = JSON.parse(GdmSchemaDocs.to_json(doc))
    bad["source"].delete("wide_sha256")
    refute_empty GdmSchemaDocs.validation_errors(bad)
  end

  def test_schema_rejects_a_string_required
    bad = JSON.parse(GdmSchemaDocs.to_json(doc))
    bad["tables"][0]["columns"][0]["required"] = "x"
    refute_empty GdmSchemaDocs.validation_errors(bad)
  end

  def test_schema_rejects_another_format_version
    bad = JSON.parse(GdmSchemaDocs.to_json(doc))
    bad["format_version"] = 1
    refute_empty GdmSchemaDocs.validation_errors(bad)
  end

  # --- README and wide.md rows that do not fit ---

  def mini(rows, bullets: "- A table\n")
    "### [things](#things)\n\n#{bullets}\n| column | type | description | foreign key (FK) | required |\n" \
      "| ------ | ---- | ----------- | ---------------- | -------- |\n#{rows}\n"
  end

  # A wide.md for mini's things table: SQL that selects t.id, and the rows.
  def mini_wide(rows = "| id | bigint | Key | [things](README.md#things) | x | things | id |")
    "```sql\nCREATE TABLE wide_things AS\n\tSELECT\n\t\tt.id\n\tFROM things AS t\n;\n```\n\n" \
      "### [wide_things](#wide_things)\n\n- Wide\n\n" \
      "| column | type | description | foreign key | required | source table | source column |\n" \
      "| ------ | ---- | ----------- | ----------- | -------- | ------------ | ------------- |\n#{rows}\n\n" \
      "## Versions\n\n### 1.0.0 - 2024-02-01\n\n- Original implementation\n"
  end

  def build_mini(readme_rows, wide = mini_wide, bullets: "- A table\n")
    GdmSchemaDocs.build(mini(readme_rows, bullets: bullets), wide, commit: COMMIT)
  end

  def test_mini_wide_table
    built = build_mini("| id | serial | Key | | x |")
    assert_empty GdmSchemaDocs.validation_errors(built)
    assert_equal [%w[things README.md], %w[wide_things wide.md]], built["tables"].map { |t| t.values_at("table", "document") }
    assert_equal({ "column" => "id", "type" => "bigint", "description" => "Key", "foreign_key" => "things", "required" => true,
                   "source_table" => "things", "source_column" => "id" }, built["tables"][1]["columns"][0])
  end

  def test_wide_md_without_tables_raises
    error = assert_raises(GdmSchemaDocs::WideError) { build_mini("| id | serial | Key | | x |", "# Nothing\n") }
    assert_match(/wide.md has no tables/, error.message)
  end

  def test_wide_md_that_disagrees_raises
    error = assert_raises(GdmSchemaDocs::WideError) do
      build_mini("| id | serial | Key | | x |", mini_wide("| id | serial | Key | [things](README.md#things) | x | things | id |"))
    end
    assert_match(/wide_things.id: the type is serial, expected bigint/, error.message)
  end

  def test_wide_md_with_unreadable_sql_raises
    wide = mini_wide.sub("t.id", "count(*)")
    error = assert_raises(GdmSchemaDocs::WideError) { build_mini("| id | serial | Key | | x |", wide) }
    assert_match(/cannot read the select item "count\(\*\)"/, error.message)
  end

  def test_a_wide_table_named_like_a_readme_table_raises
    wide = mini_wide.gsub("wide_things", "things")
    error = assert_raises(GdmSchemaDocs::ReadmeError) { build_mini("| id | serial | Key | | x |", wide) }
    assert_match(/more than one table named things/, error.message)
  end

  def test_table_without_bullets_has_empty_description
    built = build_mini("| id | serial | Key | | x |", bullets: "")
    assert_equal "", built["tables"][0]["description"]
    assert_empty GdmSchemaDocs.validation_errors(built)
  end

  def test_row_with_wrong_cell_count_raises
    error = assert_raises(GdmSchemaDocs::ReadmeError) { build_mini("| id | serial | Key |") }
    assert_match(/things\.id: the row has 3 cells/, error.message)
  end

  def test_odd_required_cell_raises
    error = assert_raises(GdmSchemaDocs::ReadmeError) { build_mini("| id | serial | Key | | yes |") }
    assert_match(/required cell is "yes"/, error.message)
  end

  # --- publish ---

  def setup_repo
    @repo = Dir.mktmpdir("gdm_docs_repo")
    @root = File.join(Dir.mktmpdir("gdm_docs_share"), "gdm_documentation")
    FileUtils.cp([README, WIDE], @repo)
    git("init", "-q")
    git("add", "README.md", "wide.md")
    git("commit", "-q", "-m", "readme and wide")
  end

  def git(*args)
    system("git", "-C", @repo, "-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false",
           "-c", "core.hooksPath=/dev/null", *args, exception: true)
  end

  def teardown
    FileUtils.rm_rf(@repo) if @repo
    FileUtils.rm_rf(File.dirname(@root)) if @root
  end

  def publish(time = Time.new(2026, 11, 3, 14, 5, 9))
    GdmSchemaDocs.publish(repo: @repo, root: @root, time: time, log: ->(_) {})
  end

  def test_publish_writes_the_dated_directory
    setup_repo
    dest = publish
    assert_equal File.join(@root, "20261103", "140509"), dest.to_s
    assert_equal %w[gdm_schema_docs.json gdm_schema_docs.schema.json], Dir.children(dest).sort
    published = JSON.parse(File.read(File.join(dest, "gdm_schema_docs.json")))
    assert_equal `git -C #{@repo} rev-parse HEAD`.strip, published["source"]["commit"]
    assert_equal Digest::SHA256.file(README).hexdigest, published["source"]["readme_sha256"]
    assert_equal Digest::SHA256.file(WIDE).hexdigest, published["source"]["wide_sha256"]
    assert_equal %w[observations supplemented_payer_reimbursements],
                 published["tables"].select { |t| t["document"] == "wide.md" }.map { |t| t["table"] }
    assert_empty GdmSchemaDocs.validation_errors(published)
    assert_equal File.read(GdmSchemaDocs::SCHEMA_PATH), File.read(File.join(dest, "gdm_schema_docs.schema.json"))
    assert_equal ["140509"], Dir.children(File.join(@root, "20261103")), "no staging directory is left"
  end

  def test_publish_refuses_an_existing_directory
    setup_repo
    publish
    assert_raises(GdmSchemaDocs::PublishRefused) { publish }
  end

  def test_publish_refuses_a_dirty_readme
    setup_repo
    File.write(File.join(@repo, "README.md"), "\n", mode: "a")
    error = assert_raises(GdmSchemaDocs::PublishRefused) { publish }
    assert_match(/README.md differs from HEAD/, error.message)
    refute File.exist?(@root), "a refused publish writes nothing"
  end

  def test_publish_refuses_a_staged_readme
    setup_repo
    File.write(File.join(@repo, "README.md"), "\n", mode: "a")
    git("add", "README.md")
    assert_raises(GdmSchemaDocs::PublishRefused) { publish }
  end

  def test_publish_refuses_a_dirty_wide_md
    setup_repo
    File.write(File.join(@repo, "wide.md"), "\n", mode: "a")
    error = assert_raises(GdmSchemaDocs::PublishRefused) { publish }
    assert_match(/wide.md differs from HEAD/, error.message)
    refute File.exist?(@root), "a refused publish writes nothing"
  end

  def test_publish_refuses_a_staged_wide_md
    setup_repo
    File.write(File.join(@repo, "wide.md"), "\n", mode: "a")
    git("add", "wide.md")
    assert_raises(GdmSchemaDocs::PublishRefused) { publish }
  end

  def test_publish_refuses_an_untracked_wide_md
    setup_repo
    git("rm", "-q", "--cached", "wide.md")
    git("commit", "-q", "-m", "untrack wide.md")
    assert_raises(GdmSchemaDocs::PublishRefused) { publish }
  end

  def test_publish_ignores_other_dirty_files
    setup_repo
    File.write(File.join(@repo, "other.txt"), "untracked")
    assert publish.exist?
  end
end
