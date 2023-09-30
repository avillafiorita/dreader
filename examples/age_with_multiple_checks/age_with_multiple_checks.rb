require 'dreader'

class Reader
  extend  Dreader::Engine

  options { first_row 2; debug true }

  #
  # Here we intentionally fail on good data
  #
  column :name do
    doc "A is the name string"

    colref 'A'

    check_raw :name_too_short do |cell|
      cell&.size < 7
    end

    check_raw :name_too_long do |cell|
      cell&.size > 10
    end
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
    errors_for_row = row[:row_errors]

    if errors_for_row.any?
      puts "ATTENTION: Record at row #{row[:row_number]} has the following errors:"
      errors_for_row.each do |error|
        puts "  " + error[:message].to_s
      end
    else
      r = Dreader::Util.simplify(row)
      puts "#{r[:name]} is #{r[:age]} years old (born on #{r[:birthdate]})"
    end
  end
end

i = Reader

i.read filename: "Birthdays.ods"
i.virtual_columns
i.mappings

