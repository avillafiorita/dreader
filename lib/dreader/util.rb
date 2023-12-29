# frozen_string_literal: true

module Dreader
  # Utilities function to simplify importing data into
  # ActiveRecords
  class Util
    # given a hash returned by Engine, return the same hash with
    # keys directly bound to the content of the :value sub-key
    #
    # Example
    #
    # hash = {name: {value: "A", ...}, surname: {value: "B", ...}}
    # simplify hash
    # {name: "A", surname: "B"}
    #
    # remove all keys which are not part of the data read (row_number and
    # row_errors)
    def self.simplify(hash)
      (hash.keys - %i[row_number row_errors]).map do |colname|
        [colname, hash[colname][:value]]
      end.to_h
    end

    # Given a "simplified" hash restructure it according to the second
    # argument.
    #
    # Use it for generating hashes with nested attributes, which
    # follows Rails conventions.
    #
    # @params:
    # - hash the hash to restructure
    # - args splat arguments which specify how to (re)structure the
    #   values in Hash.  Each element is either a symbol or a Hash
    #
    # Example
    #
    # hash = { name: "A", surname: "B", address: "via Piave", city: "Genoa" }
    #
    # restructure(hash, :name, :surname)
    # { name: "A", surname: "B" }
    #
    # restructure(hash, :name, address_attributes: [:address, :city])
    # {name: "A", address_attributes: { address: "via Piave", city: "Genoa" }
    #
    def self.restructure(hash, *new_structure)
      new_structure.to_h do |value|
        if value.instance_of?(Hash)
          [value.keys.first, self.restructure(hash, *value.values.first)]
        else
          [value, hash[value]]
        end
      end
    end

    # an alias for Hash.slice
    # keys is an array of keys
    def self.slice(hash, keys)
      hash.slice(*keys)
    end

    # remove all `keys` from `hash`
    def self.clean(hash, keys)
      hash.reject { |key, _| keys.include?(key) }
    end

    # given a hash, return a new hash with key and whose value is
    # the hash
    #
    # Example:
    #
    #    hash = {name: "A", size: 10}
    #    prepend hash, :product_attributes
    #    {product_attributes: {name: "A", size: 10}}
    #
    def self.prepend(hash, key)
      { key => hash }
    end

    #
    # Retrieve all errors related to row/col from and Array of error messages
    #
    def self.errors(errors_array, row, col = nil)
      errors_array.select do |error|
        error[:row] == row && (col.nil? || error[:col] == col)
      end
    end

    #
    # Convert a string to a given type
    #
    def self.convert(value, type, options = {})
      puts value
      puts type
      puts options

      case type
      when :integer
        value.to_i
      when :float
        value.to_f
      when :big_decimal
        BigDecimal(value)
      when :date
        date_format = options[:date_format] || "%d/%m/%Y"
        Date.strptime(value, date_format)
      else
        value
      end
    end
  end
end
