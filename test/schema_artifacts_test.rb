require_relative "test_helper"
require_relative "../lib/gdm_readme"
require "csv"
require "psych"
require "tmpdir"
require "fileutils"

# schema.csv, schema.yml, schema_arrayed.yml and schema.rb describe the tables that an ETL
# formula maps data into: the core GDM tables of README.md only. The GDM Wide tables (wide.md)
# and the ETL metadata tables (etl.md) are calculated by the ETL, so the artifacts leave them out
# (seed generalized-data-model-duy).
class SchemaArtifactsTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  CORE_TABLES = %w[
    patients practitioners facilities collections contexts_practitioners contexts clinical_codes
    measurement_details drug_exposure_details payer_reimbursements costs addresses deaths
    information_periods admission_details
  ].freeze

  def self.artifacts
    @artifacts ||= begin
      dir = Dir.mktmpdir("gdm_schema_artifacts_test")
      FileUtils.cp(%w[README.md converter.rb convert_to_schema.rb convert_to_schema_class.rb].map { |f| File.join(ROOT, f) }, dir)
      FileUtils.cp_r(File.join(ROOT, "lib"), dir)
      Dir.chdir(dir) do
        %w[converter.rb convert_to_schema.rb].each do |script|
          output = `ruby #{script} 2>&1`
          raise "#{script} failed: #{output}" unless $?.success?
        end
      end
      Minitest.after_run { FileUtils.rm_rf(dir) }
      File.join(dir, "artifacts", "schemas", "gdm")
    end
  end

  def artifact(name)
    File.join(self.class.artifacts, name)
  end

  def test_readme_documents_only_the_core_tables
    assert_equal CORE_TABLES, GdmReadme.parse_file(File.join(ROOT, "README.md")).map(&:name)
  end

  def test_etl_md_documents_only_etl_tables
    names = GdmReadme.parse_file(File.join(ROOT, "etl.md")).map(&:name)
    refute_empty names
    assert names.all? { |n| n.start_with?("etl_") }, "etl.md has tables that are not etl_ tables: #{names.reject { |n| n.start_with?('etl_') }}"
    assert_equal names.uniq, names
  end

  def test_schema_csv_has_only_the_core_tables
    assert_equal CORE_TABLES, CSV.read(artifact("schema.csv"), headers: true).map { |r| r["table"] }.uniq
  end

  def test_schema_yml_has_only_the_core_tables
    assert_equal CORE_TABLES, Psych.unsafe_load_file(artifact("schema.yml")).keys.map(&:to_s)
  end

  def test_schema_arrayed_yml_has_only_the_core_tables
    assert_equal CORE_TABLES, Psych.unsafe_load_file(artifact("schema_arrayed.yml")).map { |t| t[:name].to_s }
  end

  def test_schema_rb_has_only_the_core_tables
    tables = File.read(artifact("schema.rb")).scan(/create_table\(:(\w+)\)/).flatten
    assert_equal CORE_TABLES, tables
  end
end
