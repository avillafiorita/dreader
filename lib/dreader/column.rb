# frozen_string_literal:true

module Dreader
  # service class to implement the column DSL language
  class Column
    def initialize
      @checks_raw = {}
      @checks = {}
    end

    def doc(doc)
      @doc = doc
    end

    def colref(colref)
      @colref = colref
    end

    def check_raw(message = :unnamed_check, &block)
      @checks_raw[message] = block
    end

    def process(&block)
      @process = block
    end

    def check(message = :unnamed_check, &block)
      @checks[message] = block
    end

    def to_hash
      {
        checks_raw: @checks_raw,
        process: @process,
        checks: @checks,
        colref: @colref,
        doc: @doc
      }
    end
  end
end
