require 'dreader/version'
require 'roo'

module Dreader
  # service class to implement the column DSL language
  class Column
    def colref colref
      @colref = colref
    end

    def process &block
      @process = block
    end

    def check &block
      @check = block
    end

    def to_hash
      {process: @process, check: @check, colref: @colref }
    end
  end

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
    def self.simplify hash
      new_hash = {}
      hash.keys.map { |k| new_hash[k] = hash[k][:value] }
      new_hash
    end
    
    # given a hash returned by Engine, keep the "kept" keys in the top
    # of the hierarchy and move the "moved_key" below the
    # "subordinate_key"
    #
    # Example
    #
    # hash = {name: "A", surname: "B", address: "via XX Settembre", city: "Genoa"}
    # restructure hash, [:name, :surname], :address_attributes, [:address, :city]
    # {name: "A", surname: "B", address_attributes: {address: "via XX Settembre", city: "Genoa"}}
    #
    def self.restructure hash, kept, subordinate_key, moved_keys
      head = hash.slice kept
      subordinate = self.prepend subordinate_key, hash.slice(moved_keys)
      head.merge subordinate
    end

    # an alias for Hash.slice
    def self.slice hash, *keys 
      hash.slice keys
    end

    # remove all `keys` from `hash`
    def self.clean hash, keys
      hash.reject { |k, v| keys.include?(k) }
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
    def self.prepend hash, key
      {key => hash}
    end
  end

  #
  # This is where the real stuff begins
  #
  class Engine    
    # readable for debugging purposes
    # the options we passed 
    attr_reader :options
    # the specification of the columns to process
    attr_reader :colspec
    # the data we read
    attr_reader :table

    def initialize
      @options = {}
      @colspec = []
      @virtualcols = []
    end

    # define a DSL for options
    # any string is processed as an option and it ends up in the
    # @options hash
    def options &block
      options = Options.new
      options.instance_eval(&block)

      @options = options.to_hash
    end

    # define a DSL for column specification
    # - `name` is the name of the column
    # - `block` contains two declarations, `process` and `check`, which are
    #   used, respectively, to make a cell into the desired data and to check
    #   whether the desired data is ok
    def column name, &block
      column = Column.new
      column.instance_eval(&block)

      @colspec << column.to_hash.merge({name: name})
    end

    # virtual columns define derived attributes
    # the code specified in the virtual column is executed after reading
    # a row and before applying the mapping function
    #
    # virtual colum declarations are executed in the order in which
    # they are defined
    def virtual_column name, &block
      column = Column.new
      column.instance_eval &block

      @virtualcols << column.to_hash.merge({name: name})
    end

    # define what we do with each line we read
    # - `block` is the code which takes as input a `row` and processes
    #   `row` is a hash in which each spreadsheet cell is accessible under
    #   the column names. Each cell has the following values:
    #   :value, :error, :row_number, :col_number
    def mapping &block
      @mapping = block
    end

    # read a file and store it internally
    #
    # @param hash, a hash, possibly overriding any of the parameters
    #              set in the initial options.  This allows you, for
    #              instance, to apply the same column specification to
    #              different files and different sheets
    #
    # @return the data read from filename, in the form of an array of
    #         hashes
    def read args = {}
      hash = @options.merge(args)

      spreadsheet = Dreader::Engine.open_spreadsheet (hash[:filename])
      sheet = spreadsheet.sheet(hash[:sheet] || 0)

      @table = Array.new
      @errors = Array.new

      first_row = hash[:first_row] || 1
      last_row = hash[:last_row] || sheet.last_row

      (first_row..last_row).each do |row_number|
        r = Hash.new
        @colspec.each_with_index do |colspec, index|
          cell = sheet.cell(row_number, colspec[:colref])
          
          colname = colspec[:name]

          r[colname] = Hash.new
          r[colname][:row_number] = row_number
          r[colname][:col_number] = colspec[:colref]

          r[colname][:value] = value = colspec[:process] ? colspec[:process].call(cell) : cell

          if colspec[:check] and not colspec[:check].call(value) then
            r[colname][:error] = true
            @errors << "Error: value \"#{cell}\" for #{colname} at row #{row_number} (col #{index + 1}) does not pass the check function"
          else
            r[colname][:error] = false
          end
        end

        @table << r
      end

      @table
    end

    alias_method :load, :read

    # show to stdout the first `n` records we read from the file given the current
    # configuration
    def debug args = {}
      hash = @options.merge(args)

      # apply some defaults, if not defined in the options
      hash[:process] = true if not hash.has_key? :process # shall we apply the process function?
      hash[:check] = true if not hash.has_key? :check     # shall we check the data read?
      hash[:n] = 10 if not hash[:n]

      spreadsheet = Dreader::Engine.open_spreadsheet (hash[:filename])
      sheet = spreadsheet.sheet(hash[:sheet] || 0)

      puts "Current configuration:"
      @options.each do |k, v|
        puts "  #{k}: #{v}"
      end

      puts "Configuration used by debug:"
      hash.each do |k, v|
        puts "  #{k}: #{v}"
      end
     
      n = hash[:n]
      first_row = hash[:first_row] || 1
      last_row = first_row + n - 1

      puts "  Last row (according to roo): #{sheet.last_row}"
      puts "  Number of rows I will read in this session: #{n} (from #{first_row} to #{last_row})"
      
      (first_row..last_row).each do |row_number|
        puts "Row #{row_number} is:"
        r = Hash.new
        @colspec.each_with_index do |colspec, index|
          colname = colspec[:name]
          cell = sheet.cell(row_number, colspec[:colref])

          processed_str = ""
          checked_str = ""
          
          if hash[:process]
            processed = colspec[:process] ? colspec[:process].call(cell) : cell
            processed_str = "processed: '#{processed}' (#{processed.class})"
          end
          if hash[:check]
            processed = colspec[:process] ? colspec[:process].call(cell) : cell
            check = colspec[:check] ? colspec[:check].call(processed) : "no check specified"
            checked_str = "checked: '#{check}'"
          end

          puts "  #{colname} => orig: '#{cell}' (#{cell.class}) #{processed_str} #{checked_str} (column: '#{colspec[:colref]}')"
        end
      end
    end

    # return an array of strings with all the errors we have encounterd
    # an empty array is a good news
    def errors
      @errors
    end

    def virtual_columns
      # execute the virtual column specification
      @virtualcols.each do |virtualcol|
        @table.each do |r|
          # add the cell to the table
          r[virtualcol[:name]] = {
            value: virtualcol[:process].call(r),
            virtual: true,
          }
        end
      end
    end

    # apply the mapping code to the array
    # it makes sense to invoke it only once
    #
    # the mapping is applied only if it defined
    def process
      @table.each do |r|
        @mapping.call(r) if @mapping
      end
    end

    def to_s
      @table.to_s
    end

    private

    def self.open_spreadsheet(filename)
      case File.extname(filename)
      when ".csv" then Roo::CSV.new(filename)
      when ".tsv" then Roo::CSV.new(filename, csv_options: {col_sep: "\t"})
      when ".ods" then Roo::OpenOffice.new(filename)
      when ".xls" then Roo::Excel.new(filename)
      when ".xlsx" then Roo::Excelx.new(filename)
      else raise "Unknown extension: #{File.extname(filename)}"
      end
    end
  end

end
