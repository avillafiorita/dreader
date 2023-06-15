require 'dreader'

i = Dreader::Engine.new

i.options do
  first_row 2
end

i.column :name do
  doc "A is the name string"
  colref 'A'
end

i.column :birthdate do
  doc "Birthdate contains a full date (i.e., including the year)"
  colref 'B'

  process do |c|
    Date.parse(c)
  end
end

i.column :place_of_birth do
  doc "This is a string, a city (the interesting part is that it is in column E"
  colref 'E'
end

# only xlsx at the moment
i.generate_template template_filename: "birthdays.xlsx"

