#
# This demonstrates that variables are local
# 

require "dreader"

class OneReader
  extend Dreader::Engine

  options do
    first_row 2
    debug true
  end
end

class AnotherReader
  extend Dreader::Engine

  options do
    filename "filename"
  end
end

r1 = OneReader
r2 = AnotherReader

puts r1.declared_options
puts r2.declared_options
