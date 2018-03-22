require 'dreader/version'
require 'roo'

module Dreader
  # service class to implement the column DSL language
  class Column
    def process &block
      @process = block
    end

    def check &block
      @check = block
    end

    def to_hash
      {process: @process, check: @check }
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
    attr_reader :array

    def initialize
      @options = {}
      @colspec = []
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

    # define what we do with each line we read
    # - `block` is the code which takes as input a `row` and processes
    #   `row` is a hash in which each spreadsheet cell is accessible under
    #   the column names. Each cell has the following values:
    #   :value, :error, :row_number, :col_number
    def mapping &block
      @mapping = block
    end

    # read a file and store it internally
    # return the data we read in the form of an array of hashes
    def read filename=nil
      spreadsheet = Dreader::Engine.open_spreadsheet (filename || @options[:filename])
      sheet = spreadsheet.sheet(@options[:sheet] || 0)

      @array = Array.new
      @errors = Array.new

      first_row = @options[:first_row] || 1
      last_row = @options[:last_row] || sheet.last_row

      (first_row..last_row).each do |row_number|

        row = sheet.row(row_number)

        r = Hash.new
        @colspec.each_with_index do |colspec, index|
          colname = colspec[:name]

          r[colname] = Hash.new

          r[colname][:row_number] = row_number
          r[colname][:col_number] = index + 1

          r[colname][:value] = value = colspec[:process] ? colspec[:process].call(row[index]) : row[index]

          if colspec[:check] and not colspec[:check].call(value) then
            r[colname][:error] = true
            @errors << "Error: value \"#{row[index]}\" for #{colname} at row #{row_number} (col #{index + 1})"
          else
            r[colname][:error] = false
          end
        end

        @array << r
      end

      @array
    end

    # return an array of strings with all the errors we have encounterd
    # an empty array is a good news
    def errors
      @errors
    end

    # apply the mapping code to the array
    # it makes sense to invoke it only 
    def process
      @array.each do |r|
        @mapping.call(r)
      end
    end

    def to_s
      @array.to_s
    end

    private

    def self.open_spreadsheet(filename)
      case File.extname(filename)
      when ".csv" then Roo::CSV.new(filename)
      when ".ods" then Roo::OpenOffice.new(filename)
      when ".xls" then Roo::Excel.new(filename)
      when ".xlsx" then Roo::Excelx.new(filename)
      else raise "Unknown file type: #{filename}"
      end
    end
  end

end
