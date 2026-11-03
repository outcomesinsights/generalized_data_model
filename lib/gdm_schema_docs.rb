require "digest"
require "json"
require "json_schemer"
require "open3"
require "pathname"
require_relative "gdm_readme"

# Makes gdm_schema_docs.json, the documentation of each GDM table and column, from README.md,
# and publishes it to a dated directory on samba.
#
# The format is a contract with roobetl, which ships the file in each GDM dataset and stops on
# any other format or format_version. schemas/gdm_schema_docs.schema.json describes it:
#
#   { "format": "gdm-schema-docs", "format_version": 1,
#     "source": { "commit": "<git sha of HEAD>", "readme_sha256": "<sha256 of README.md>" },
#     "tables": [ { "table": "patients", "description": "<bullet lines, joined by newline>",
#                   "columns": [ { "column": "id", "type": "serial",
#                                  "description": "Surrogate key for record",
#                                  "foreign_key": null, "required": true } ] } ] }
#
# Every key is always present. Tables and columns keep README order.
module GdmSchemaDocs
  FORMAT = "gdm-schema-docs".freeze
  FORMAT_VERSION = 1
  FILE_NAME = "gdm_schema_docs.json".freeze
  ROOT = Pathname.new(File.expand_path("..", __dir__))
  SCHEMA_PATH = ROOT + "schemas" + "gdm_schema_docs.schema.json"
  DEFAULT_PUBLISH_ROOT = Pathname.new("/mnt/samba/data/reference/gdm_documentation")

  # README.md has a row or a table that does not fit the format. The message names it.
  class ReadmeError < StandardError; end

  # The publish did not happen, or a published copy is wrong. The message says why.
  class PublishRefused < StandardError; end

  # The document for README.md's text, stamped with commit. Raises ReadmeError when a row
  # does not fit the format.
  def self.build(readme_text, commit:)
    tables = GdmReadme.parse(readme_text)
    raise ReadmeError, "README.md has no tables" if tables.empty?

    duplicates = tables.map(&:name).tally.select { |_, n| n > 1 }.keys
    raise ReadmeError, "README.md has more than one table named #{duplicates.join(', ')}" unless duplicates.empty?

    {
      "format" => FORMAT,
      "format_version" => FORMAT_VERSION,
      "source" => { "commit" => commit, "readme_sha256" => Digest::SHA256.hexdigest(readme_text) },
      "tables" => tables.map { |table| table_doc(table) }
    }
  end

  def self.table_doc(table)
    raise ReadmeError, "table #{table.name.inspect} has no column rows" if table.columns.empty?

    names = table.columns.map(&:name).tally.select { |_, n| n > 1 }.keys
    raise ReadmeError, "table #{table.name} has more than one column named #{names.join(', ')}" unless names.empty?

    {
      "table" => table.name,
      "description" => table.description_lines.join("\n"),
      "columns" => table.columns.map { |column| column_doc(column) }
    }
  end

  def self.column_doc(column)
    where = "#{column.table}.#{column.name}"
    unless [4, 5].include?(column.cells.length)
      raise ReadmeError, "#{where}: the row has #{column.cells.length} cells, expected 4 or 5: #{column.cells.inspect}"
    end
    unless [nil, "", "x"].include?(column.required_cell)
      raise ReadmeError, "#{where}: the required cell is #{column.required_cell.inspect}, expected \"x\" or empty"
    end

    {
      "column" => column.name,
      "type" => column.type,
      "description" => column.comment.to_s,
      "foreign_key" => column.foreign_key,
      "required" => column.required?
    }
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

  # Writes the document for repo's README.md and HEAD to path, after it validates.
  def self.build_file(repo, path)
    repo = Pathname.new(repo)
    doc = build(File.read(repo + "README.md", encoding: "UTF-8"), commit: git(repo, "rev-parse", "HEAD").strip)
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
  # directory. It refuses, and writes nothing, when README.md differs from HEAD (so the commit
  # stamp is true), when the document does not match the schema, or when the directory exists.
  # It writes into a hidden staging directory and checks the copies before it renames the
  # staging directory to the dated name, so a reader never sees a dated directory with a bad copy.
  def self.publish(repo:, root:, time:, log: method(:puts))
    repo = Pathname.new(repo)
    root = Pathname.new(root)
    dest = dest_dir(root, time)

    git(repo, "ls-files", "--error-unmatch", "README.md")
    dirty = git(repo, "status", "--porcelain", "--", "README.md")
    raise PublishRefused, "README.md differs from HEAD; commit it first (#{dirty.strip})" unless dirty.empty?
    raise PublishRefused, "#{dest} exists already; a published directory is never overwritten" if dest.exist?
    raise PublishRefused, "#{root.parent} is not a directory; is the share there?" unless root.parent.directory?

    commit = git(repo, "rev-parse", "HEAD").strip
    readme = File.read(repo + "README.md", encoding: "UTF-8")
    doc = build(readme, commit: commit)
    errors = validation_errors(doc)
    raise PublishRefused, "the document does not match the schema: #{errors.join('; ')}" unless errors.empty?

    json = to_json(doc)
    expected = {
      FILE_NAME => Digest::SHA256.hexdigest(json),
      SCHEMA_PATH.basename.to_s => Digest::SHA256.file(SCHEMA_PATH).hexdigest
    }
    log.call("commit #{commit}")
    log.call("readme_sha256 #{doc['source']['readme_sha256']}")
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
