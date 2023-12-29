# frozen_string_literal:true

module Dreader
  # service class to implement the options DSL language
  class Options
    # List of keys we support in options and which are not understood by the
    # CSV reader
    #
    # We remove them when reading the CSV file
    NON_CSV_KEYS = %i[
      filename sheet first_row last_row logger logger_level date_format
    ].freeze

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
