require "dreader/version"
require "roo"
require "logger"
require "fast_excel"

module Dreader
  # service class to implement the column DSL language
  class Column
    def doc(doc)
      @doc = doc
    end

    def colref(colref)
      @colref = colref
    end

    def check_raw(&block)
      @check_raw = block
    end

    def check_raw_message(msg)
      @check_raw_message = msg
    end

    def process(&block)
      @process = block
    end

    def check(&block)
      @check = block
    end

    def check_message(msg)
      @check_message = msg
    end

    def to_hash
      {
        check_raw: @check_raw,
        check_raw_message: @check_raw_message,
        process: @process,
        check: @check,
        check_message: @check_message,
        colref: @colref,
        doc: @doc
      }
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

  #
  # This is where the real stuff begins
  #
  class Engine
    # readable for debugging purposes
    # the options we passed
    attr_reader :options
    # the specification of the columns to process
    attr_reader :colspec
    # the specification of the virtual columns
    attr_reader :virtualcols
    # the data we read
    attr_reader :table

    def initialize
      @options = {}
      @colspec = []
      @virtualcols = []

      @logger = Logger.new($stdout)
      @logger.level = Logger::WARN
    end

    # define a DSL for options
    # any string is processed as an option and it ends up in the
    # @options hash
    def options(&block)
      options = Options.new
      options.instance_eval(&block)

      @options = options.to_hash
    end

    # define a DSL for column specification
    # - `name` is the name of the column
    # - `block` contains two declarations, `process` and `check`, which are
    #   used, respectively, to make a cell into the desired data and to check
    #   whether the desired data is ok
    def column(name, &block)
      column = Column.new
      column.instance_eval(&block)

      if name.instance_of?(Hash)
        @colspec << column.to_hash.merge({ name: name.keys.first, colref: name.values.first })
      else
        @colspec << column.to_hash.merge({ name: name })
      end
    end

    # bulk declare columns we intend to read
    #
    # - hash is a hash in the form { symbolic_name: colref }
    #
    # i.bulk_declare {name: "B", age: "C"} is equivalent to:
    # 
    # i.column :name do
    #   colref "B"
    # end
    # i.column :age do
    #   colref "C"
    # end
    #
    # i.bulk_declare {name: "B", age: "C"} do
    #   process do |cell|
    #     cell.strip
    #   end
    # end
    #
    # is equivalent to:
    #
    # i.column :name do
    #   colref "B"
    #   process do |cell|
    #     cell.strip
    #   end
    # end
    # i.column :age do
    #   colref "C"
    #   process do |cell|
    #     cell.strip
    #   end
    # end
    def bulk_declare(hash, &block)
      hash.each_key do |key|
        column = Column.new
        column.colref hash[key]
        column.instance_eval(&block) if block

        @colspec << column.to_hash.merge({ name: key })
      end
    end

    alias columns bulk_declare

    # virtual columns define derived attributes
    # the code specified in the virtual column is executed after reading
    # a row and before applying the mapping function
    #
    # virtual colum declarations are executed in the order in which
    # they are defined
    def virtual_column(name, &block)
      column = Column.new
      column.instance_eval &block

      @virtualcols << column.to_hash.merge({ name: name })
    end

    # define what we do with each line we read
    # - `block` is the code which takes as input a `row` and processes
    #   `row` is a hash in which each spreadsheet cell is accessible under
    #   the column names. Each cell has the following values:
    #   :value, :error, :row_number, :col_number
    def mapping(&block)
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
    def read(args = {})
      if !args.instance_of?(Hash)
        @logger.error "#{__callee__}: this function takes a Hash as input"
        exit
      end

      full_options = (@options || {}).merge(args)

      spreadsheet = Dreader::Engine.open_spreadsheet (full_options[:filename])
      sheet = spreadsheet.sheet(full_options[:sheet] || 0)

      @table = []
      @errors = []

      @logger = full_options[:logger] if full_options[:logger]
      @logger.level = full_options[:logger_level] if full_options[:logger_level]

      first_row = full_options[:first_row] || 1
      last_row = full_options[:last_row] || sheet.last_row

      (first_row..last_row).each do |row_number|
        r = Hash.new
        @colspec.each_with_index do |colspec, index|
          cell = sheet.cell(row_number, colspec[:colref])
          colname = colspec[:name]

          r[colname] = Hash.new
          r[colname][:row_number] = row_number
          r[colname][:col_number] = colspec[:colref]

          coord = "row #{row_number} (col #{colspec[:colref]}, value: #{cell})"

          # check raw data
          begin
            if colspec[:check_raw] && !colspec[:check_raw].call(cell)
              r[colname][:error] = true
              @errors << {
                callee: __callee__,
                cell_value: cell,
                colname: colname,
                row: row_number,
                col: colspec[:colref],
                message: colspec[:check_raw_message] || :check_raw_failed
              }
            else
              r[colname][:error] = false
            end
          rescue => e
            @logger.error "#{__callee__}: 'check_raw' for :#{colname} raised an exception at #{coord}"
            raise e
          end

          # process data
          begin
            r[colname][:value] = value = colspec[:process] ? colspec[:process].call(cell) : cell
          rescue => e
            @logger.error "#{__callee__}: 'process' for :#{colname} raised an exception at #{coord}"
            raise e
          end

          # check data after process
          begin
            if colspec[:check] && !colspec[:check].call(value)
              r[colname][:error] = true
              @errors << {
                callee: __callee__,
                cell_value: cell,
                colname: colname,
                row: row_number,
                col: colspec[:colref],
                message: colspeck[:check_message] || :check_failed
              }
            else
              r[colname][:error] = r[colname][:error] ? r[colname][:error] : false
            end
          rescue => e
            @logger.error "#{__callee__}: 'check' specification for :#{colname} raised an exception at #{coord}"
            raise e
          end
        end

        @table << r
      end

      @table
    end

    alias load read

    def correct_headers(hash = {})
      output = compare_headers
      output.values.map { |x| x[:correct] }.all?(true)
    end

    def compare_headers(hash = {})
      options = @options.merge(hash)

      spreadsheet = Dreader::Engine.open_spreadsheet(options[:filename])
      sheet = spreadsheet.sheet(options[:sheet] || 0)
      header_row_number = options[:first_row] - 1 || 1

      output_hash = {}
      @colspec.map do |colspec|
        cell = sheet.cell(row_number, colspec[:colref])
        human_readable = colspec[:name].to_s.split("_").map(&:capitalize).join(" ")

        output_hash[colspec[:colref]] = {
          header_in_spec: colspec[:name],
          human_readable: human_readable,
          header_in_file: cell,
          correct: cell == human_readable
        }
      end

      output_hash
    end

    # generate a template from the column specification
    # first row is a header, determined by colspec
    # second row includes the documentation string, to document values in
    # the columns
    def generate_template(hash = {})
      options = @options.merge(hash)
      filename = options[:template_filename]

      workbook = FastExcel.open(filename, constant_memory: true)
      worksheet = workbook.add_worksheet("Template")

      # first_row is indexed from 1 by roo and from 0 by FastExcel
      first_row = [(options[:first_row] || 0) - 2, 0].max
      bold = workbook.bold_format

      #
      # somehow fast excel seems to allow to set cells row by row
      #

      # here we write the first row
      @colspec.each do |colspec|
        human_readable = colspec[:name].to_s.split("_").map(&:capitalize).join(" ")
        colref = colref_to_i(colspec[:colref])
        worksheet.write_string(first_row, colref, human_readable, bold)
      end

      # here we write the second row
      @colspec.each do |colspec|
        colref = colref_to_i(colspec[:colref])
        worksheet.write_string(first_row + 1, colref, colspec[:doc], nil)
      end

      workbook.close
    end

    # get (processed) row number
    #
    # - row_number is the row to get: index starts at 1.
    #
    # get_row(1) get the first line read, that is, the row specified
    # by `first_row` in `options` (or in read)
    #
    # You need to invoke read first
    def get_row(row_number)
      if row_number > @table.size
        @logger.error "#{__callee__}: 'row_number' is out of range (did you invoke read?)"
        exit
      elsif row_number <= 0
        @logger.error "#{__callee__}: 'row_number' is zero or negative (first row is 1)."
      else
        @table[row_number - 1]
      end
    end

    # show to stdout the first `n` records we read from the file given the current
    # configuration
    def debug(args = {})
      if args.instance_of?(Hash)
        options = @options.merge(args)
      else
        @logger.error "#{__callee__}: this function takes a Hash as input"
        exit
      end

      # apply some defaults, if not defined in the options
      [:check_raw, :process, :check].map do |key|
        options[key] = true unless options.key?(key)
      end
      options[:n] ||= 10 unless options[:n]

      spreadsheet = Dreader::Engine.open_spreadsheet(options[:filename])
      sheet = spreadsheet.sheet(options[:sheet] || 0)

      @logger.info "Current configuration:"
      @options.each do |key, value|
        @logger.info "  #{key}: #{value}"
      end

      @logger.info "Configuration used by debug:"
      options.each do |key, value|
        @logger.info "  #{key}: #{value}"
      end
      
      n = options[:n]
      first_row = options[:first_row] || 1
      last_row = first_row + n - 1

      @logger.info "Last row (according to roo): #{sheet.last_row}"
      @logger.info "Number of rows in this session: #{n} (from #{first_row} to #{last_row})"
      
      (first_row..last_row).each do |row_number|
        puts "Row #{row_number} is:"
        r = Hash.new
        @colspec.each_with_index do |colspec, index|
          colname = colspec[:name]
          cell = sheet.cell(row_number, colspec[:colref])

          processed_str = ""
          checked_str = ""
          
          coord = "row #{row_number} (col #{index + 1}, value: #{cell})"

          if options[:check_raw]
            begin
              check = colspec[:check_raw] ? colspec[:check_raw].call(cell) : "no check_raw specified"
              checked_str = "checked: '#{check}'"
            rescue => e
              @logger.error "#{__callee__}: 'check_raw' for #{colname} raised an exception at #{coord}"
              raise e
            end
          end

          if options[:process]
            begin
              processed = colspec[:process] ? colspec[:process].call(cell) : cell
              processed_str = "processed: '#{processed}' (#{processed.class})"
            rescue => e
              @logger.error "#{__callee__}: 'check' for :#{colname} raised an exception at #{coord}"
              raise e
            end
          end

          if options[:check]
            begin
              processed = colspec[:process] ? colspec[:process].call(cell) : cell
              check = colspec[:check] ? colspec[:check].call(processed) : "no check specified"
              checked_str = "checked: '#{check}'"
            rescue => e
              @logger.error "#{__callee__}: 'check' for #{colname} raised an exception at #{coord}"
              raise e
            end
          end

          @logger.info "  #{colname} => orig: '#{cell}' (#{cell.class}) #{processed_str} #{checked_str} (column: '#{colspec[:colref]}')"
        end
      end
    end

    # return an array of strings with all the errors we have encounterd
    # an empty array is a good news
    attr_reader :errors

    def virtual_columns
      # execute the virtual column specification
      @table.each do |row|
        @virtualcols.each do |virtualcol|
          begin
            # add the cell to the table
            row[virtualcol[:name]] = {
              value: virtualcol[:process].call(row),
              virtual: true
            }
          rescue => e
            coord = "row #{row[row.keys.first][:row_number]}"
            @logger.error "#{__callee__}: 'process' specification for :#{virtualcol[:name]} raised an exception at #{coord}"
            raise e
          end
        end
      end
    end

    # apply the mapping code to the array
    # it makes sense to invoke it only once
    #
    # the mapping is applied only if it defined
    def process
      @table.each { |row| @mapping&.call(row) }
    end

    def to_s
      @table.to_s
    end

    private

    def self.open_spreadsheet(filename)
      ext = File.extname(filename)

      case ext
      when ".csv" then Roo::CSV.new(filename)
      when ".tsv" then Roo::CSV.new(filename, csv_options: { col_sep: "\t" })
      when ".ods" then Roo::OpenOffice.new(filename)
      when ".xls" then Roo::Excel.new(filename)
      when ".xlsx" then Roo::Excelx.new(filename)
      else raise "Unknown extension: #{ext}"
      end
    end

    def colref_to_i(colref)
      return colref if colref.instance_of?(Integer)
      value = 0
      power = 1
      colref.to_s.reverse.split("").map do |char|
        value = value + power * (1 + char.ord - 'A'.ord)
        power = power * 26
      end
      value - 1
    end


  end
end
