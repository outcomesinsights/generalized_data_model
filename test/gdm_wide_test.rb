require_relative "test_helper"
require_relative "../lib/gdm_wide"

class GdmWideTest < Minitest::Test
  README = File.expand_path("../README.md", __dir__)
  WIDE = File.expand_path("../wide.md", __dir__)

  def readme_tables
    @readme_tables ||= GdmReadme.parse_file(README)
  end

  def readme_column(table, column)
    readme_tables.find { |t| t.name == table }&.columns&.find { |c| c.name == column }
  end

  def wide_text
    @wide_text ||= File.read(WIDE, encoding: "UTF-8")
  end

  def wide_tables
    @wide_tables ||= GdmWide.parse(wide_text)
  end

  def sql_tables
    @sql_tables ||= GdmWide.sql_tables(wide_text, readme_tables)
  end

  def each_wide_column
    wide_tables.each { |t| t.columns.each { |c| yield t, c } }
  end

  # --- the real wide.md against the real README.md ---

  # The summary check that GdmSchemaDocs.build also runs. The tests below repeat each rule on
  # its own, so a failure names the rule.
  def test_wide_md_agrees_with_readme_and_its_sql
    assert_empty GdmWide.problems(readme_tables, wide_text)
  end

  def test_the_wide_tables
    assert_equal %w[observations supplemented_payer_reimbursements], wide_tables.map(&:name)
    assert_equal [53, 25], wide_tables.map { |t| t.columns.length }
    wide_tables.each do |t|
      refute_empty t.description_lines, t.name
      assert t.description_lines.all? { |l| l.start_with?("- ") }, t.name
    end
  end

  def test_the_version_headings_are_not_tables
    assert_includes wide_text, "### 1.0.0 - 2024-02-01"
    refute_includes wide_tables.map(&:name), nil
  end

  def test_every_row_has_seven_cells
    each_wide_column { |t, c| assert_equal 7, c.cells.length, "#{t.name}.#{c.name}" }
  end

  def test_every_source_column_is_in_readme
    each_wide_column do |t, c|
      refute_nil readme_column(GdmWide.source_table(c), GdmWide.source_column(c)),
                 "#{t.name}.#{c.name}: README.md has no #{GdmWide.source_table(c)}.#{GdmWide.source_column(c)}"
    end
  end

  def test_every_type_is_the_source_type_with_serial_as_bigint
    each_wide_column do |t, c|
      source = readme_column(GdmWide.source_table(c), GdmWide.source_column(c))
      expected = source.type == "serial" ? "bigint" : source.type
      assert_equal expected, c.type, "#{t.name}.#{c.name}"
    end
  end

  # The source column's foreign key, except that a copied `id` refers to a row of its source
  # table, so its foreign key is that table.
  def test_every_foreign_key_is_the_source_foreign_key_or_the_table_of_a_copied_id
    each_wide_column do |t, c|
      source_table = GdmWide.source_table(c)
      source = readme_column(source_table, GdmWide.source_column(c))
      if source.name == "id"
        assert_equal ["[#{source_table}](README.md##{source_table})", source_table],
                     [c.foreign_key_cell, c.foreign_key], "#{t.name}.#{c.name}"
      else
        assert_equal [source.foreign_key], [c.foreign_key], "#{t.name}.#{c.name}"
        assert_equal source.foreign_key_cell.to_s.gsub("](#", "](README.md#"), c.foreign_key_cell.to_s, "#{t.name}.#{c.name}"
      end
    end
  end

  def test_the_copied_ids
    copied = wide_tables.flat_map do |t|
      t.columns.select { |c| GdmWide.source_column(c) == "id" }.map { |c| [t.name, c.name, c.foreign_key] }
    end
    assert_equal [%w[observations id clinical_codes], %w[observations context_id contexts],
                  %w[observations collection_id collections],
                  %w[observations drug_exposure_detail_id drug_exposure_details],
                  %w[observations admission_detail_id admission_details],
                  %w[observations measurement_detail_id measurement_details],
                  %w[supplemented_payer_reimbursements id payer_reimbursements]], copied
  end

  # Required only when the source column is required and comes from the base table; the other
  # tables are LEFT JOINed.
  def test_required_only_for_required_columns_of_the_base_table
    base = { "observations" => "clinical_codes", "supplemented_payer_reimbursements" => "payer_reimbursements" }
    assert_equal base, sql_tables.to_h { |t| [t.name, t.base_table] }
    each_wide_column do |t, c|
      source = readme_column(GdmWide.source_table(c), GdmWide.source_column(c))
      expected = source.required? && GdmWide.source_table(c) == base[t.name]
      assert_equal expected, c.required?, "#{t.name}.#{c.name}"
    end
  end

  def test_the_rows_are_the_sql_select_list_in_order
    assert_equal wide_tables.map(&:name), sql_tables.map(&:name)
    wide_tables.zip(sql_tables).each do |table, select|
      assert_equal select.items.map { |i| [i.column, i.source_table, i.source_column] },
                   table.columns.map { |c| [c.name, GdmWide.source_table(c), GdmWide.source_column(c)] }, table.name
    end
  end

  # The select list read from the SQL text with a plain regexp, without GdmWide.sql_tables.
  def test_the_select_lists_read_without_the_parser
    lists = wide_text.scan(/^\tSELECT\n(.*?)^\tFROM/m).map { |(body)| body.lines.map { |l| l.strip.chomp(",") } }
    assert_equal 2, lists.length
    observations, supplemented = lists
    assert_equal observations.map { |item| item.split(/\s+AS\s+|\./).last },
                 wide_tables[0].columns.map(&:name)
    assert_equal "pr.*", supplemented.first
    pr = readme_tables.find { |t| t.name == "payer_reimbursements" }.columns.map(&:name)
    assert_equal pr + supplemented.drop(1).map { |item| item.split(/\s+AS\s+|\./).last },
                 wide_tables[1].columns.map(&:name)
  end

  # A column that keeps its source name keeps its README description (with links to README.md).
  # A renamed column may adapt it.
  def test_unrenamed_columns_keep_the_readme_description
    each_wide_column do |t, c|
      next unless c.name == GdmWide.source_column(c)

      source = readme_column(GdmWide.source_table(c), GdmWide.source_column(c))
      assert_equal GdmWide.readme_link(source.comment), c.comment, "#{t.name}.#{c.name}"
    end
  end

  # --- mini documents: each disagreement is found ---

  MINI_README = <<~MD.freeze
    ### [things](#things)

    - Things

    | column   | type   | description   | foreign key (FK)      | required |
    | -------- | ------ | ------------- | --------------------- | -------- |
    | id       | serial | Key           |                       | x        |
    | owner_id | bigint | The owner     | [owners](#owners)     | x        |
    | label    | text   | A label       |                       |

    ### [owners](#owners)

    - Owners

    | column | type   | description | foreign key (FK) | required |
    | ------ | ------ | ----------- | ---------------- | -------- |
    | id     | serial | Key         |                  | x        |
    | name   | text   | Name        |                  | x        |
  MD

  MINI_ROWS = [
    "| id | bigint | Key | [things](README.md#things) | x | things | id |",
    "| owner_id | bigint | The owner | [owners](README.md#owners) | x | things | owner_id |",
    "| label | text | A label | | | things | label |",
    "| owner_name | text | Name of the owner | | | owners | name |"
  ].freeze

  def mini_wide(rows = MINI_ROWS, select: "t.*,\n\t\to.name AS owner_name")
    "```sql\nCREATE TABLE wide_things AS\n\tSELECT\n\t\t#{select}\n\tFROM things AS t\n" \
      "\tLEFT JOIN owners AS o ON (t.owner_id = o.id)\n;\n```\n\n" \
      "### [wide_things](#wide_things)\n\n- Wide things\n\n" \
      "| column | type | description | foreign key | required | source table | source column |\n" \
      "| ------ | ---- | ----------- | ----------- | -------- | ------------ | ------------- |\n" \
      "#{rows.join("\n")}\n\n## Versions\n\n### 1.0.0 - 2024-02-01\n\n- Original implementation\n"
  end

  def mini_problems(rows = MINI_ROWS, **kw)
    GdmWide.problems(GdmReadme.parse(MINI_README), mini_wide(rows, **kw))
  end

  def with_row(index, row)
    MINI_ROWS.dup.tap { |rows| rows[index] = row }
  end

  def test_mini_agrees
    assert_empty mini_problems
  end

  def test_mini_star_expands_in_readme_order
    sql = GdmWide.sql_tables(mini_wide, GdmReadme.parse(MINI_README)).first
    assert_equal "things", sql.base_table
    assert_equal [%w[id things id], %w[owner_id things owner_id], %w[label things label], %w[owner_name owners name]],
                 sql.items.map { |i| [i.column, i.source_table, i.source_column] }
  end

  def test_a_source_column_missing_from_readme
    problems = mini_problems(with_row(3, "| owner_name | text | Name | | | owners | full_name |"),
                             select: "t.*,\n\t\to.full_name AS owner_name")
    assert_includes problems, "wide_things.owner_name: README.md has no column owners.full_name"
  end

  def test_a_serial_type_kept
    assert_includes mini_problems(with_row(0, "| id | serial | Key | [things](README.md#things) | x | things | id |")),
                    "wide_things.id: the type is serial, expected bigint"
  end

  def test_a_wrong_type
    assert_includes mini_problems(with_row(2, "| label | int | A label | | | things | label |")),
                    "wide_things.label: the type is int, expected text"
  end

  def test_a_missing_foreign_key
    problems = mini_problems(with_row(1, "| owner_id | bigint | The owner | | x | things | owner_id |"))
    assert_includes problems, 'wide_things.owner_id: the foreign key cell is "", expected "[owners](README.md#owners)"'
  end

  def test_a_copied_id_without_the_foreign_key_of_its_table
    problems = mini_problems(with_row(0, "| id | bigint | Key | | x | things | id |"))
    assert_includes problems, 'wide_things.id: the foreign key cell is "", expected "[things](README.md#things)"'
  end

  def test_an_extra_foreign_key
    problems = mini_problems(with_row(2, "| label | text | A label | [owners](README.md#owners) | | things | label |"))
    assert_includes problems, 'wide_things.label: the foreign key cell is "[owners](README.md#owners)", expected ""'
  end

  def test_a_required_column_of_a_joined_table
    problems = mini_problems(with_row(3, "| owner_name | text | Name of the owner | | x | owners | name |"))
    assert_includes problems, 'wide_things.owner_name: the required cell is "x", expected ""'
  end

  def test_a_required_base_column_not_marked
    assert_includes mini_problems(with_row(0, "| id | bigint | Key | [things](README.md#things) | | things | id |")),
                    'wide_things.id: the required cell is "", expected "x"'
  end

  def test_rows_in_another_order
    problems = mini_problems(MINI_ROWS.values_at(1, 0, 2, 3))
    assert(problems.any? { |p| p.start_with?("wide_things: the rows (column, source table, source column) differ") })
  end

  def test_a_row_missing
    problems = mini_problems(MINI_ROWS.first(3))
    assert(problems.any? { |p| p.start_with?("wide_things: the rows (column, source table, source column) differ") })
  end

  def test_a_wrong_source_table
    problems = mini_problems(with_row(3, "| owner_name | text | Name of the owner | | | things | label |"))
    assert(problems.any? { |p| p.start_with?("wide_things: the rows (column, source table, source column) differ") })
  end

  def test_a_row_with_six_cells
    assert_includes mini_problems(with_row(2, "| label | text | A label | | | things |")),
                    "wide_things.label: the row has 6 cells, expected 7"
  end

  def test_a_documented_table_without_sql
    wide = mini_wide.sub("CREATE TABLE wide_things", "CREATE TABLE other_things")
    problems = GdmWide.problems(GdmReadme.parse(MINI_README), wide)
    assert_includes problems, 'the documented tables ["wide_things"] differ from the SQL\'s tables ["other_things"]'
  end

  def test_star_of_a_table_missing_from_readme
    wide = mini_wide.sub("FROM things AS t", "FROM gadgets AS t")
    error = assert_raises(GdmWide::SqlError) { GdmWide.problems(GdmReadme.parse(MINI_README), wide) }
    assert_match(/names gadgets, which README.md does not have/, error.message)
  end

  def test_an_unknown_alias
    error = assert_raises(GdmWide::SqlError) { mini_problems(select: "t.*,\n\t\tx.name AS owner_name") }
    assert_match(/unknown alias x/, error.message)
  end

  def test_readme_link
    assert_equal "[owners](README.md#owners) and [concept](https://example.com/cdm.html#CONCEPT)",
                 GdmWide.readme_link("[owners](#owners) and [concept](https://example.com/cdm.html#CONCEPT)")
    assert_equal "", GdmWide.readme_link(nil)
  end
end
