require "dreader"

class Reader
  extend Dreader::Engine

  options do
    first_row 2
    debug true
  end

  column :name do
    doc "A is the name string"
    colref 'A'
  end

  column :birthdate do
    doc "Birthdate contains a full date (i.e., including the year)"
    colref 'B'

    process do |c|
      Date.parse(c)
    end
  end

  virtual_column :age do
    process do |row|
      birthdate = row[:birthdate][:value]
      birthday = Date.new(Date.today.year, birthdate.month, birthdate.day)
      today = Date.today

      [0, today.year - birthdate.year - (birthday < today ? 1 : 0)].max
    end
  end

  mapping do |row|
    r = Dreader::Util.simplify(row)
    puts "#{r[:name]} is #{r[:age]} years old (born on #{r[:birthdate]})"
  end
end

i = Reader
i.read filename: "Birthdays.ods"
i.virtual_columns
i.mappings

#
# Here we can do further processing on the data
#
File.open("ages.txt", "w") do |file|
  i.table.each do |row|
    unless row[:row_errors].any?
      file.puts "#{row[:name][:value]} #{row[:age][:value]}"
    end
  end
end
