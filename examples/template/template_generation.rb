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

i.example({ name: "Galileo Galilei", birthdate: "15/02/1564", place_of_birth: "Pisa" })
i.example({ name: "Cyrus McCormick", birthdate: "15/02/1809" })
i.example({ name: "Charles Lewis Tiffany", birthdate: "15/02/1812" })
i.example({ name: "Ernest Shackleton", birthdate: "15/02/1874" })
i.example({ name: "Yelena Bonner", birthdate: "15/02/1923" })
i.example({ name: "Matt Groening", birthdate: "15/02/1954", place_of_birth: "USA" })

# only xlsx at the moment
i.generate_template template_filename: "birthdays.xlsx"

