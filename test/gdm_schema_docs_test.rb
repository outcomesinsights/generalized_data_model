require_relative "test_helper"
require_relative "../lib/gdm_schema_docs"
require "tmpdir"
require "fileutils"

class GdmSchemaDocsTest < Minitest::Test
  README = File.expand_path("../README.md", __dir__)
  COMMIT = "0123456789abcdef0123456789abcdef01234567".freeze

  def doc
    @doc ||= GdmSchemaDocs.build(File.read(README, encoding: "UTF-8"), commit: COMMIT)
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
    assert_equal 1, doc["format_version"]
    assert_equal({ "commit" => COMMIT, "readme_sha256" => Digest::SHA256.file(README).hexdigest }, doc["source"])
  end

  # The table names and their order, read from the headings without the parser.
  def test_every_readme_table_in_readme_order
    headings = File.readlines(README).grep(/^### /).map { |l| GdmHelpers.extract(l) }
    assert_equal headings, doc["tables"].map { |t| t["table"] }
    assert_includes headings, "etl_vocabulary_ids"
    assert_equal 19, headings.length
  end

  # The number of column rows, counted without the parser: table lines that are neither the
  # header row nor the separator.
  def test_every_readme_column
    rows = File.readlines(README).grep(/^\|/).reject { |l| l =~ /^\|\s*column\s*\|/ || l =~ /-{4,}/ }
    assert_equal rows.length, doc["tables"].sum { |t| t["columns"].length }
  end

  def test_every_key_always_present
    doc["tables"].each do |t|
      assert_equal %w[table description columns], t.keys
      t["columns"].each do |c|
        assert_equal %w[column type description foreign_key required], c.keys
        assert_includes [true, false], c["required"]
      end
    end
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
                   "foreign_key" => nil, "required" => true }, column("patients", "id"))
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

  def test_schema_rejects_a_string_required
    bad = JSON.parse(GdmSchemaDocs.to_json(doc))
    bad["tables"][0]["columns"][0]["required"] = "x"
    refute_empty GdmSchemaDocs.validation_errors(bad)
  end

  def test_schema_rejects_another_format_version
    bad = JSON.parse(GdmSchemaDocs.to_json(doc))
    bad["format_version"] = 2
    refute_empty GdmSchemaDocs.validation_errors(bad)
  end

  # --- README rows that do not fit ---

  def mini(rows, bullets: "- A table\n")
    "### [things](#things)\n\n#{bullets}\n| column | type | description | foreign key (FK) | required |\n" \
      "| ------ | ---- | ----------- | ---------------- | -------- |\n#{rows}\n"
  end

  def test_table_without_bullets_has_empty_description
    built = GdmSchemaDocs.build(mini("| id | serial | Key | | x |", bullets: ""), commit: COMMIT)
    assert_equal "", built["tables"][0]["description"]
    assert_empty GdmSchemaDocs.validation_errors(built)
  end

  def test_row_with_wrong_cell_count_raises
    error = assert_raises(GdmSchemaDocs::ReadmeError) { GdmSchemaDocs.build(mini("| id | serial | Key |"), commit: COMMIT) }
    assert_match(/things\.id: the row has 3 cells/, error.message)
  end

  def test_odd_required_cell_raises
    error = assert_raises(GdmSchemaDocs::ReadmeError) { GdmSchemaDocs.build(mini("| id | serial | Key | | yes |"), commit: COMMIT) }
    assert_match(/required cell is "yes"/, error.message)
  end

  # --- publish ---

  def setup_repo
    @repo = Dir.mktmpdir("gdm_docs_repo")
    @root = File.join(Dir.mktmpdir("gdm_docs_share"), "gdm_documentation")
    FileUtils.cp(README, @repo)
    git("init", "-q")
    git("add", "README.md")
    git("commit", "-q", "-m", "readme")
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

  def test_publish_ignores_other_dirty_files
    setup_repo
    File.write(File.join(@repo, "other.txt"), "untracked")
    assert publish.exist?
  end
end
