require_relative "gdm_readme"

# Parses the GDM Wide tables out of wide.md and checks them against README.md.
#
# wide.md documents each wide table the way README.md documents a GDM table: a
# `### [name](#name)` heading, bullet lines and a pipe table, so GdmReadme.parse reads it. A wide
# row has seven cells: column, type, description, foreign key, required, source table and source
# column. The version headings (`### 1.0.0 - 2024-02-01`) are not links, so GdmReadme gives them
# no name, and parse drops them.
#
# wide.md also holds the SQL that makes each wide table. sql_tables reads the select lists.
# problems lists each place where the rows disagree with the SQL or with README.md.
module GdmWide
  # One column of a select list: the name it has in the wide table, and the README table and
  # column that it comes from.
  SelectItem = Struct.new(:column, :source_table, :source_column, keyword_init: true)

  # A CREATE TABLE ... AS SELECT in wide.md. base_table is the table after FROM; the other
  # tables are LEFT JOINed to it.
  SqlTable = Struct.new(:name, :base_table, :items, keyword_init: true)

  # A select list or a FROM clause in wide.md that this parser does not read. The message names it.
  class SqlError < StandardError; end

  CELLS = 7
  SELECT_ITEM = /\A(\w+)\.(\*|\w+)(?:\s+AS\s+(\w+))?\z/i

  def self.parse_file(path)
    parse(File.read(path, encoding: "UTF-8"))
  end

  # The wide tables, in wide.md order (GdmReadme::Table, with GdmReadme::Column rows).
  def self.parse(text)
    GdmReadme.parse(text).select(&:name)
  end

  def self.source_table(column)
    column.cells[5]
  end

  def self.source_column(column)
    column.cells[6]
  end

  # wide.md links a GDM table to its heading in README.md. A README cell with a `(#name)` link
  # becomes `(README.md#name)` in wide.md; other links stay as they are.
  def self.readme_link(cell)
    cell.to_s.gsub("](#", "](README.md#")
  end

  # The foreign key cell of a wide column that copies source, a README.md column of source_table:
  # the source column's foreign key, with links to README.md. A copied `id` refers to a row of
  # its table, so its foreign key is that table.
  def self.wide_foreign_key_cell(source_table, source)
    source.name == "id" ? "[#{source_table}](README.md##{source_table})" : readme_link(source.foreign_key_cell)
  end

  # The type of a wide column whose source column has README type `type`. A copied surrogate
  # key is not a serial.
  def self.wide_type(type)
    type == "serial" ? "bigint" : type
  end

  # The SqlTable of each CREATE TABLE ... AS SELECT in the ```sql blocks of wide.md, in order.
  # `alias.*` becomes one item for each column of the aliased README table, in README order.
  def self.sql_tables(text, readme_tables)
    readme = readme_tables.to_h { |t| [t.name, t] }
    text.scan(/^```sql\n(.*?)^```/m).flatten.flat_map do |sql|
      sql.scan(/CREATE TABLE (\w+) AS\s+SELECT\s+(.*?)\s+FROM\s+(.*?);/m).map do |name, select, from|
        base = from.match(/\A(\w+)\s+AS\s+(\w+)/i) or raise SqlError, "#{name}: cannot read the FROM clause #{from.inspect}"
        aliases = ([base.captures] + from.scan(/JOIN\s+(\w+)\s+AS\s+(\w+)/i)).to_h { |table, al| [al, table] }
        items = select.split(",").map(&:strip).flat_map do |expression|
          md = SELECT_ITEM.match(expression) or raise SqlError, "#{name}: cannot read the select item #{expression.inspect}"
          al, column, as = md.captures
          table = aliases[al] or raise SqlError, "#{name}: #{expression.inspect} uses the unknown alias #{al}"
          if column == "*"
            source = readme[table] or raise SqlError, "#{name}: #{expression.inspect} names #{table}, which README.md does not have"
            source.columns.map { |c| SelectItem.new(column: c.name, source_table: table, source_column: c.name) }
          else
            [SelectItem.new(column: as || column, source_table: table, source_column: column)]
          end
        end
        SqlTable.new(name: name, base_table: base[1], items: items)
      end
    end
  end

  # Each place where the wide tables of wide_text disagree with their SQL or with README.md, as
  # strings. Empty when they agree.
  def self.problems(readme_tables, wide_text)
    readme = readme_tables.to_h { |t| [t.name, t.columns.to_h { |c| [c.name, c] }] }
    wide = parse(wide_text)
    sql = sql_tables(wide_text, readme_tables).to_h { |t| [t.name, t] }
    problems = []
    unless wide.map(&:name) == sql.keys
      problems << "the documented tables #{wide.map(&:name)} differ from the SQL's tables #{sql.keys}"
    end

    wide.each do |table|
      select = sql[table.name] or next
      rows = table.columns.map { |c| [c.name, source_table(c), source_column(c)] }
      items = select.items.map { |i| [i.column, i.source_table, i.source_column] }
      unless rows == items
        problems << "#{table.name}: the rows (column, source table, source column) differ from the SQL select list; " \
                    "rows #{rows.inspect}, SQL #{items.inspect}"
      end

      table.columns.each do |column|
        where = "#{table.name}.#{column.name}"
        unless column.cells.length == CELLS
          problems << "#{where}: the row has #{column.cells.length} cells, expected #{CELLS}"
          next
        end

        source = readme.dig(source_table(column), source_column(column))
        unless source
          problems << "#{where}: README.md has no column #{source_table(column)}.#{source_column(column)}"
          next
        end

        type = wide_type(source.type)
        problems << "#{where}: the type is #{column.type}, expected #{type}" unless column.type == type
        fk = wide_foreign_key_cell(source_table(column), source)
        unless column.foreign_key_cell.to_s == fk
          problems << "#{where}: the foreign key cell is #{column.foreign_key_cell.inspect}, expected #{fk.inspect}"
        end
        required = source.required? && source_table(column) == select.base_table ? "x" : ""
        unless column.required_cell.to_s == required
          problems << "#{where}: the required cell is #{column.required_cell.inspect}, expected #{required.inspect}"
        end
      end
    end
    problems
  end
end
