require 'psych'
require 'pathname'
require 'csv'
require_relative 'lib/gdm_helpers'
require_relative 'lib/gdm_readme'

schema = {}

artifacts_dir = Pathname.new("artifacts") + "schemas" + "gdm"
artifacts_dir.mkpath

def extract(link)
  GdmHelpers.extract(link)
end

def is_primary?(column, type)
  GdmHelpers.is_primary?(column, type)
end

def convert(name, type)
  db_type = case type.to_sym
  when :int
    "Integer"
  when :text
    "String"
  when :bigint, :serial
    :Bigint
  when :float
    "Float"
  when :date
    "Date"
  when :boolean
    "TrueClass"
  else
    raise "Unknown type #{type}"
  end

  result = { type: db_type }
  result.merge!(primary_key: true) if is_primary?(name, type)
  result
end

CSV.open(artifacts_dir + "schema.csv", "w") do |csv|
  csv << %w(table column type comment foreign_key required)
  GdmReadme.parse_file("README.md").each do |gdm_table|
    table = gdm_table.name.to_sym
    gdm_table.columns.each do |column|
      name = column.name.to_sym
      type = column.type.to_sym
      foreign_key = column.foreign_key
      comment = column.comment
      csv << [table, name, type, comment, foreign_key, column.required_cell]
      schema[table] ||= { columns: {} }
      schema[table][:columns][name] = convert(name, type).merge(comment: comment)
      schema[table][:columns][name].merge!(foreign_key: foreign_key) unless foreign_key.nil? || foreign_key.empty?
      schema[table][:columns][name].merge!(null: false) if column.required?
    end
  end
end

arrayed_schema = schema.map do |table_name, table|
  columns = table[:columns].map do |column_name, column|
    { name: column_name }.merge(column)
  end
  { name: table_name, columns: columns}
end
File.write(artifacts_dir + "schema.yml", schema.to_yaml)
File.write(artifacts_dir + "schema_arrayed.yml", arrayed_schema.to_yaml)
