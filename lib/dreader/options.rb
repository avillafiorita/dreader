# frozen_string_literal:true

module Dreader
  # service class to implement the options DSL language
  class Options
    def initialize
      @attributes = {}
    end

    def method_missing(name, *args, _block)
      @attributes[name] = args[0]
    end

    def respond_to_missing?(method, *)
      method != "to_hash"
    end

    def to_hash
      @attributes
    end
  end
end
