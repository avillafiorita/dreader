module Dreader
  # service class to implement the options DSL language
  class Options
    def initialize
      @attributes = {}
    end

    def method_missing(name, *args, &block)
      @attributes[name] = args[0]
    end

    def to_hash
      @attributes
    end
  end
end
