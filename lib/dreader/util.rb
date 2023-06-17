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
    # remove all keys which do not have a [:value] (for instance row_errors
    # and row_number)
    def self.simplify(hash)
      new_hash = {}
      hash.keys.map do |colname|
        new_hash[colname] = hash[colname][:value] if hash[colname].key?(:value)
      end.compact
      new_hash
    end

    # given a hash returned by Engine, keep the "kept" keys in the top
    # of the hierarchy and move the "moved_key" below the
    # "subordinate_key"
    #
    # Example
    #
    # hash = { name: "A", surname: "B", address: "via XX Settembre", city: "Genoa" }
    # restructure hash, [:name, :surname], :address_attributes, [:address, :city]
    # {name: "A", surname: "B", address_attributes: {address: "via XX Settembre", city: "Genoa"}}
    #
    def self.restructure(hash, kept, subordinate_key, moved_keys)
      head = hash.slice kept
      subordinate = prepend subordinate_key, hash.slice(moved_keys)
      head.merge subordinate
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

    # no need to use new fancy names: use the same name Ruby uses
    alias reject clean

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
  end
end
