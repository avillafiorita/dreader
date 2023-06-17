require "roo"
require "logger"
require "fast_excel"

require "dreader/column"
require "dreader/options"
require "dreader/util"

module Dreader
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

    # define a DSL for multiple column specification (bulk_declare)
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

      options = (@options || {}).merge(args)

      @logger = options[:logger] if options[:logger]
      @logger.level = options[:logger_level] if options[:logger_level]

      spreadsheet = Dreader::Engine.open_spreadsheet (options[:filename])
      sheet = spreadsheet.sheet(options[:sheet] || 0)
      first_row = options[:first_row] || 1
      last_row = options[:last_row] || sheet.last_row

      debug = options[:debug] == true
      if debug
        # override some defaults
        @logger.level = Logger::DEBUG

        # override the number of lines read
        options[:n] ||= 10 unless options[:n]
        last_row = options[:first_row] + options[:n].to_i - 1

        # apply some defaults for debugging, if not defined in the options
        [:check_raw, :process, :check].map do |key|
          options[key] = true unless options.key?(key)
        end

        @logger.info "Current configuration:"
        @options.each do |key, value|
          @logger.info "  #{key}: #{value}"
        end

        @logger.info "Configuration used by debug:"
        options.each do |key, value|
          @logger.info "  #{key}: #{value}"
        end
      end
      
      @table = []
      @errors = []

      (first_row..last_row).each do |row_number|
        r = Hash.new
        r[:row_errors] = []
        r[:row_number] = row_number
        
        @colspec.each_with_index do |colspec, index|
          cell = sheet.cell(row_number, colspec[:colref])
          colname = colspec[:name]

          r[colname] = Hash.new
          r[colname][:row] = row_number
          r[colname][:col] = colspec[:colref]
          r[colname][:error] = false

          coord = "row #{row_number} (col #{colspec[:colref]}, value: #{cell})"

          # check raw data
          colspec[:checks_raw].each do |error_message, check_function|
            begin
              pass = check_function.call(cell)

              @logger.debug "raw_check #{error_message}: '#{pass}'" if debug

              if !pass
                r[colname][:error] = true
                error = {
                  callee: __callee__, cell_value: cell, colname: colname,
                  row: row_number, col: colspec[:colref], message: error_message
                }
                @errors << error
                r[:row_errors] << error
              end
            rescue => e
              @logger.error "#{__callee__}: check_raw (#{error_message}) for :#{colname} raised an exception at #{coord}"
              raise e
            end
          end

          # process data
          begin
            processed = colspec[:process] ? colspec[:process].call(cell) : cell

            @logger.debug "processed: '#{processed}' (#{processed.class})" if debug

            r[colname][:value] = value = processed
          rescue => e
            @logger.error "#{__callee__}: 'process' for :#{colname} raised an exception at #{coord}"
            raise e
          end

          # check data after process
          colspec[:checks].each do |error_message, check_function|
            begin
              pass = check_function.call(value)

              @logger.debug "check #{error_message}: '#{pass}'" if debug

              if !pass
                r[colname][:error] = true
                error = {
                  callee: __callee__, cell_value: cell, colname: colname,
                  row: row_number, col: colspec[:colref], message: error_message
                }
                @errors << error
                r[:row_errors] << error
              end

            rescue => e
              @logger.error "#{__callee__}: check (#{error_message}) for :#{colname} raised an exception at #{coord}"
              raise e
            end
          end

          @table << r
        end
      end

      @table
    end

    alias load read

    # show to stdout the first `n` records we read from the file given the current
    # configuration
    def debug(args = {})
      read(args.merge({ debug: true }))
    end

    #
    # headers validation functions
    #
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

    # return an array of hashes with all the errors we have encounterd
    # an empty array is a good news
    attr_reader :errors

    def virtual_columns
      # execute the virtual column specification
      @table.each do |row|
        @virtualcols.each do |virtualcol|
          # check raw data
          virtualcol[:checks_raw].each do |error_message, check_function|
            begin
              pass = check_function.call(row)

              @logger.debug "virtual_column #{colname} raw_check #{error_message}: '#{pass}'" if debug

              if !pass
                r[colname][:error] = true
                @errors << {
                  callee: __callee__, cell_value: :row, colname: colname,
                  row: row_number, col: colspec[:colref], message: error_message
                }
              else
                r[colname][:error] = false
              end
            rescue => e
              @logger.error "#{__callee__}: check_raw (#{error_message}) for :#{colname} raised an exception at #{coord}"
              raise e
            end
          end

          begin
            # add the cell to the table
            row[virtualcol[:name]] = {
              value: virtualcol[:process].call(row),
              virtual: true
            }
          rescue => e
            coord = "row #{row[row.keys.first][:row_number]}"
            @logger.error "#{__callee__}: check_raw/process/raw specification for :#{virtualcol[:name]} raised an exception at #{coord}"
            raise e
          end

          # check data after process
          virtualcol[:checks].each do |error_message, check_function|
            begin
              pass = check_function.call(row)

              @logger.debug "virtual_column #{colname}, check #{error_message}: '#{pass}'" if debug

              if !pass
                r[colname][:error] = true
                @errors << {
                  callee: __callee__, cell_value: :row, colname: colname,
                  row: row_number, col: colspec[:colref], message: error_message
                }
              else
                r[colname][:error] = r[colname][:error] ? r[colname][:error] : false
              end

            rescue => e
              @logger.error "#{__callee__}: check (#{error_message}) for :#{colname} raised an exception at #{coord}"
              raise e
            end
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
