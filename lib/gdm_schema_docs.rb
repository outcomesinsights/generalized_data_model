require "digest"
require "json"
require "json_schemer"
require "open3"
require "pathname"
require_relative "gdm_readme"
require_relative "gdm_wide"

# Makes gdm_schema_docs.json, the documentation of each GDM table and column (from README.md),
# of each GDM Wide table and column (from wide.md) and of each ETL metadata table and column
# (from etl.md), and publishes it to a dated directory on samba.
#
# The format is a contract with roobetl, which ships the file in each GDM dataset and stops on
# any other format or format_version. schemas/gdm_schema_docs.schema.json describes it:
#
#   { "format": "gdm-schema-docs", "format_version": 3,
#     "source": { "commit": "<git sha of HEAD>", "readme_sha256": "<sha256 of README.md>",
#                 "wide_sha256": "<sha256 of wide.md>", "etl_sha256": "<sha256 of etl.md>" },
#     "tables": [ { "table": "patients", "document": "README.md",
#                   "description": "<bullet lines, joined by newline>",
#                   "columns": [ { "column": "id", "type": "serial",
#                                  "description": "Surrogate key for record",
#                                  "foreign_key": null, "required": true,
#                                  "source_table": null, "source_column": null } ] },
#                 { "table": "observations", "document": "wide.md", "description": "...",
#                   "columns": [ { "column": "context_start_date", "type": "date",
#                                  "description": "Start date of the context (yyyy-mm-dd)",
#                                  "foreign_key": null, "required": false,
#                                  "source_table": "contexts", "source_column": "start_date" } ] },
#                 { "table": "etl_info", "document": "etl.md", "description": "...",
#                   "columns": [ ... ] } ] }
#
# Every key is always present. The README tables come first, in README order, then the wide
# tables, in wide.md order, then the ETL tables, in etl.md order. Columns keep the order of their
# document. source_table and source_column are null for a README or ETL table. For a wide table
# they name the README table and column that the value comes from.
#
# Version 1 had only the README tables, and had no wide_sha256, document, source_table or
# source_column. Version 2 had the README and wide tables. In version 2, README.md also had four
# ETL tables (etl_info, etl_information_types, etl_tables, etl_vocabulary_ids). Version 3 moves
# them to etl.md, adds etl_sha256, the document etl.md and the column type json.
module GdmSchemaDocs
  FORMAT = "gdm-schema-docs".freeze
  FORMAT_VERSION = 3
  README = "README.md".freeze
  WIDE = "wide.md".freeze
  ETL = "etl.md".freeze
  DOCUMENTS = [README, WIDE, ETL].freeze
  ETL_PREFIX = "etl_".freeze
  FILE_NAME = "gdm_schema_docs.json".freeze
  ROOT = Pathname.new(File.expand_path("..", __dir__))
  SCHEMA_PATH = ROOT + "schemas" + "gdm_schema_docs.schema.json"
  DEFAULT_PUBLISH_ROOT = Pathname.new("/mnt/samba/data/reference/gdm_documentation")

  # README.md has a row or a table that does not fit the format. The message names it.
  class ReadmeError < StandardError; end

  # wide.md has a row or a table that does not fit the format, or it disagrees with README.md
  # or with its own SQL (GdmWide.problems). The message names it.
  class WideError < StandardError; end

  # etl.md has a row or a table that does not fit the format, or a table whose name does not
  # start with etl_. The message names it.
  class EtlError < StandardError; end

  # The publish did not happen, or a published copy is wrong. The message says why.
  class PublishRefused < StandardError; end

  # The document for the text of README.md, wide.md and etl.md, stamped with commit. Raises
  # ReadmeError when a README.md row does not fit the format, WideError when a wide.md row does
  # not fit the format or wide.md disagrees with README.md, and EtlError when an etl.md row or
  # table does not fit the format.
  def self.build(readme_text, wide_text, etl_text, commit:)
    readme_tables = GdmReadme.parse(readme_text)
    raise ReadmeError, "README.md has no tables" if readme_tables.empty?

    # The README rows first: GdmWide.problems reads them, so their format errors come first.
    readme_docs = readme_tables.map { |table| table_doc(table, README) }

    wide_tables = GdmWide.parse(wide_text)
    raise WideError, "wide.md has no tables" if wide_tables.empty?

    problems = begin
      GdmWide.problems(readme_tables, wide_text)
    rescue GdmWide::SqlError => e
      raise WideError, "wide.md: #{e.message}"
    end
    raise WideError, "wide.md disagrees with README.md or with its SQL: #{problems.join('; ')}" unless problems.empty?

    etl_tables = GdmReadme.parse(etl_text)
    raise EtlError, "etl.md has no tables" if etl_tables.empty?

    misnamed = etl_tables.map(&:name).reject { |name| name.start_with?(ETL_PREFIX) }
    raise EtlError, "etl.md has tables whose names do not start with #{ETL_PREFIX}: #{misnamed.join(', ')}" unless misnamed.empty?

    duplicates = (readme_tables + wide_tables + etl_tables).map(&:name).tally.select { |_, n| n > 1 }.keys
    raise ReadmeError, "README.md, wide.md and etl.md have more than one table named #{duplicates.join(', ')}" unless duplicates.empty?

    {
      "format" => FORMAT,
      "format_version" => FORMAT_VERSION,
      "source" => { "commit" => commit, "readme_sha256" => Digest::SHA256.hexdigest(readme_text),
                    "wide_sha256" => Digest::SHA256.hexdigest(wide_text),
                    "etl_sha256" => Digest::SHA256.hexdigest(etl_text) },
      "tables" => readme_docs + wide_tables.map { |table| table_doc(table, WIDE) } +
                  etl_tables.map { |table| table_doc(table, ETL) }
    }
  end

  # The error class and the allowed cell counts of a row in document.
  def self.row_rules(document)
    case document
    when WIDE then [WideError, [GdmWide::CELLS]]
    when ETL then [EtlError, [4, 5]]
    else [ReadmeError, [4, 5]]
    end
  end

  def self.table_doc(table, document)
    error, = row_rules(document)
    raise error, "#{document}: table #{table.name.inspect} has no column rows" if table.columns.empty?

    names = table.columns.map(&:name).tally.select { |_, n| n > 1 }.keys
    raise error, "#{document}: table #{table.name} has more than one column named #{names.join(', ')}" unless names.empty?

    {
      "table" => table.name,
      "document" => document,
      "description" => table.description_lines.join("\n"),
      "columns" => table.columns.map { |column| column_doc(column, document) }
    }
  end

  def self.column_doc(column, document)
    where = "#{document}: #{column.table}.#{column.name}"
    error, cell_counts = row_rules(document)
    unless cell_counts.include?(column.cells.length)
      raise error, "#{where}: the row has #{column.cells.length} cells, expected #{cell_counts.join(' or ')}: #{column.cells.inspect}"
    end
    unless [nil, "", "x"].include?(column.required_cell)
      raise error, "#{where}: the required cell is #{column.required_cell.inspect}, expected \"x\" or empty"
    end

    wide = document == WIDE
    {
      "column" => column.name,
      "type" => column.type,
      "description" => column.comment.to_s,
      "foreign_key" => column.foreign_key,
      "required" => column.required?,
      "source_table" => wide ? GdmWide.source_table(column) : nil,
      "source_column" => wide ? GdmWide.source_column(column) : nil
    }
  end

  # The document for the README.md, wide.md and etl.md of repo, stamped with commit.
  def self.build_repo(repo, commit:)
    repo = Pathname.new(repo)
    build(*DOCUMENTS.map { |name| File.read(repo + name, encoding: "UTF-8") }, commit: commit)
  end

  def self.schemer
    JSONSchemer.schema(SCHEMA_PATH)
  end

  # The schema errors of doc (a parsed JSON document), as strings. Empty when it is valid.
  def self.validation_errors(doc)
    schemer.validate(doc).map { |error| error["error"] }
  end

  def self.to_json(doc)
    "#{JSON.pretty_generate(doc)}\n"
  end

  def self.git(repo, *args)
    out, err, status = Open3.capture3("git", "-C", repo.to_s, *args)
    raise PublishRefused, "git #{args.join(' ')} failed: #{err.strip}" unless status.success?
    out
  end

  # Writes the document for repo's README.md, wide.md, etl.md and HEAD to path, after it validates.
  def self.build_file(repo, path)
    repo = Pathname.new(repo)
    doc = build_repo(repo, commit: git(repo, "rev-parse", "HEAD").strip)
    errors = validation_errors(doc)
    raise ReadmeError, "the document does not match the schema: #{errors.join('; ')}" unless errors.empty?

    path = Pathname.new(path)
    path.dirname.mkpath
    path.write(to_json(doc))
    path
  end

  def self.publish_root
    env = ENV.fetch("GDM_DOCS_PUBLISH_ROOT", "")
    env.empty? ? DEFAULT_PUBLISH_ROOT : Pathname.new(env)
  end

  # root/<YYYYmmdd>/<HHMMSS>: the directory that a publish at time `time` writes.
  def self.dest_dir(root, time)
    Pathname.new(root) + time.strftime("%Y%m%d") + time.strftime("%H%M%S")
  end

  # Publishes gdm_schema_docs.json and the schema to dest_dir(root, time) and returns that
  # directory. It refuses, and writes nothing, when README.md, wide.md or etl.md differs from HEAD
  # (so the commit stamp is true), when the document does not match the schema, or when the
  # directory exists. It writes into a hidden staging directory and checks the copies before it
  # renames the staging directory to the dated name, so a reader never sees a dated directory with
  # a bad copy.
  def self.publish(repo:, root:, time:, log: method(:puts))
    repo = Pathname.new(repo)
    root = Pathname.new(root)
    dest = dest_dir(root, time)

    DOCUMENTS.each do |name|
      git(repo, "ls-files", "--error-unmatch", name)
      dirty = git(repo, "status", "--porcelain", "--", name)
      raise PublishRefused, "#{name} differs from HEAD; commit it first (#{dirty.strip})" unless dirty.empty?
    end
    raise PublishRefused, "#{dest} exists already; a published directory is never overwritten" if dest.exist?
    raise PublishRefused, "#{root.parent} is not a directory; is the share there?" unless root.parent.directory?

    commit = git(repo, "rev-parse", "HEAD").strip
    doc = build_repo(repo, commit: commit)
    errors = validation_errors(doc)
    raise PublishRefused, "the document does not match the schema: #{errors.join('; ')}" unless errors.empty?

    json = to_json(doc)
    expected = {
      FILE_NAME => Digest::SHA256.hexdigest(json),
      SCHEMA_PATH.basename.to_s => Digest::SHA256.file(SCHEMA_PATH).hexdigest
    }
    log.call("commit #{commit}")
    log.call("readme_sha256 #{doc['source']['readme_sha256']}")
    log.call("wide_sha256 #{doc['source']['wide_sha256']}")
    log.call("etl_sha256 #{doc['source']['etl_sha256']}")
    log.call("tables #{doc['tables'].length}, columns #{doc['tables'].sum { |t| t['columns'].length }}")

    dest.parent.mkpath
    staging = dest.parent + ".#{dest.basename}.staging-#{Process.pid}"
    staging.mkdir
    (staging + FILE_NAME).write(json)
    # write, not FileUtils.cp: cp keeps the checkout's mode bits, and the share's readers need the share's defaults.
    (staging + SCHEMA_PATH.basename).binwrite(SCHEMA_PATH.binread)

    expected.each do |name, sha|
      actual = Digest::SHA256.file(staging + name).hexdigest
      raise PublishRefused, "copy #{staging + name} has SHA-256 #{actual}, expected #{sha} (staging kept)" unless actual == sha

      log.call("sha256 #{sha}  #{name}")
    end
    copied_errors = validation_errors(JSON.parse((staging + FILE_NAME).read))
    raise PublishRefused, "the copy does not match the schema (staging kept: #{staging})" unless copied_errors.empty?

    raise PublishRefused, "#{dest} appeared during the publish; staging kept: #{staging}" if dest.exist?

    staging.rename(dest)
    dest
  end
end
