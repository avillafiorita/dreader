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
    def self.simplify(hash)
      new_hash = {}
      hash.keys.map { |key| new_hash[key] = hash[key][:value] }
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

    # get all keys with
    def self.errors(hash)
      hash.values.map { |value| value[:errors] }.any?(false)
    end
  end
end
