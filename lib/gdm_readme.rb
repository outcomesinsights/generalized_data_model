require_relative "gdm_helpers"

# Parses the GDM tables out of README.md, which is the source of truth for the schema.
#
# The rules are the ones converter.rb has always used:
#   * a `### [name](#name)` heading starts a table; GdmHelpers.extract gives its name;
#   * a line with four or more dashes (the `|---|` separator) starts the column rows;
#   * a blank line ends the column rows.
# In addition, the non-blank lines between the heading and the first table line (`| ...`)
# are the table's description: the bullet lines, kept verbatim (nested bullets keep their
# indentation).
#
# converter.rb, bin/gdm_schema_docs and the tests all read README.md through this parser.
module GdmReadme
  Table = Struct.new(:name, :description_lines, :columns, keyword_init: true)

  # cells are the stripped cells of the row, without the outer pipes. README rows have
  # four cells (no required cell) or five.
  Column = Struct.new(:table, :name, :type, :comment, :foreign_key_cell, :required_cell, :cells,
                      keyword_init: true) do
    # The table name that the foreign key cell links to, or nil.
    def foreign_key
      GdmHelpers.extract(foreign_key_cell)
    end

    # True when the required cell has a value ("x" in README.md).
    def required?
      !required_cell.nil? && !required_cell.strip.empty?
    end
  end

  def self.parse_file(path)
    parse(File.read(path, encoding: "UTF-8"))
  end

  def self.parse(text)
    tables = []
    table = nil
    collect = false
    in_description = false

    text.each_line do |line|
      line = line.chomp
      case line
      when /^\###\s*(.+)/
        table = Table.new(name: GdmHelpers.extract(Regexp.last_match(1)), description_lines: [], columns: [])
        tables << table
        collect = false
        in_description = true
        next
      when /-{4,}/
        collect = true
        in_description = false
        next
      when ""
        collect = false
        next
      end

      in_description = false if line.start_with?("|")

      if collect
        cells = line.gsub(/(^\||\|$)/, "").split("|").map(&:strip)
        name, type, comment, foreign_key_cell, required_cell = cells
        table.columns << Column.new(table: table.name, name: name, type: type, comment: comment,
                                    foreign_key_cell: foreign_key_cell, required_cell: required_cell,
                                    cells: cells)
      elsif in_description
        table.description_lines << line
      end
    end
    tables
  end
end
