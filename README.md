# Dreader

A simple DSL built on top of [Roo](https://github.com/roo-rb/roo) to
read and process tabular data (CSV, LibreOffice, Excel).

This gem allows you to:

1. specify the structure of some tabular data you want to process
2. debug and check correctness of the data you read
3. read a file and process it, that is, execute code for each cell and
   each row of the file

If your data require elaborations which cannot be performed line by
line, you can also access all the data read by the gem and manipulate
it as you need.

The input data can be in CSV (comma or tab separated), LibreOffice,
and Excel.

We use it to import data into Rails application, but the gem can used
in any Ruby application.

The gem should be relatively easy to use, despite its name: *dread*
stands for *d*ata *r*eader.

The gem depends on `roo`, from which we leverage all data
reading/parsing facilities and which allows us to achieve what we want
in about 250 lines of code.


## Installation

Add this line to your application's Gemfile:

```ruby
gem 'dreader'
```

And then execute:

    $ bundle

Or install it yourself as:

    $ gem install dreader

## Usage

Require `dreader` and declare an instance of the `Dreader::Engine` class:

```ruby
require 'dreader'

i = Dreader::Engine.new
```

Specify parsing option, using the following syntax:

```ruby
i.options do
  filename 'example.ods'
  
  sheet 'Sheet 1'

  first_row 1
  last_row 20
end
```

where:

* (optional) `filename` is the file to read.  If not specified, you
  will have to supply a filename when loading the file.  The extension
  determines the file type.  **Use `tsv` for tab-separated files.**
* (optional) `first_row` is the first line to read (use `2` if your
  file has a header)
* (optional) `last_row` is the last line to read. If not specified, we
  will rely on `roo` to determine the last row
* (optional) `sheet` is the sheet name or number to read from. If not
  specified, the first (default) sheet is used

Specify the structure of your file, for the columns you are interested
to process.  You have to specify a name (used to access data) and a
column reference (used to read data from the file).

You can also specify two ruby blocks, `process` and `check` to
preprocess data and to check for errors.

For instance, given the following file:

| Name | Surname | Age |
|------|---------|-----|
| John | Doe     | 30  |
| Jane | Doe     | 31  |
| ...  | ...     | ... |

we could use the following declaration to specify the data to read:

```ruby
# we want to access column 1 using :name
# :name should be non nil and of length greater than 0
i.column :name do
  colref 1
  check do |x|
    x and x.length > 0
  end
end

# we want to access column 3 (Age) using :age
# :age should be non nil and of length greater than 0
i.column :age do
  colref 3
  
  # make sure the column is transformed into an integer
  process do |x|
    x.to_i
  end
  
  # check age is defined and greater than zero
  check do |x|
    x and x.length > 0
  end
end 

# we don't care about any other column (and, therefore, 
# we are done with our declarations)
```

Notice that `colref` can be a string (e.g., `'A'`) or an integer
(first column is one).

Notice also that if `process` and `check` are specified, then `check`
will receive the result of invoking `process` on the cell value.  This
makes sense if process is used to make the cell value more accessible
to ruby code (e.g., transforming a string into an integer).

Finally we can specify how we process lines, using the `mapping`
directive.  Mapping takes an arbitrary piece of ruby code, which can
reference the fields of a row.

For instance:

```ruby
i.mapping do |row|
  puts "#{row[:name][:value]} is #{row[:age][:value]} years old"
end
```

Notice that the data read from a line is stored in a hash which uses
the column names and stores names in the `:value` key.

Now we are all set and we can start working with the data.

First use `read` or `load` (synonyms), to read all data and put it
into a `@table` instance variable.  This function uses the `column`
declarations to read data and executes the `process` and `check`
functions for each cell read.

```ruby
i.read
```

We can now use `errors` to see whether any of the `check` functions
failed:

```ruby
array_of_strings = i.errors
array_of_strings ech do |error_line|
  puts error_line
end
```

Now we can process the file with the `process` function, which
executes the `mapping` directive for each line read from the file.

```ruby
i.process
```

If you need to perform more complex elaborations on the data, you can
also directly access all data read, using the `table` method, which
returns an array of hashes (see next section for the details).

```ruby
i.table
```

For further details and a couple of working examples, look in the
examples directory.


## Digging deeper

The `read` method fills a `@table` instance variable with an array of
hashes.  Each hash represents a line of the file. 

Each hash contains one key per column, following your specification.
Its value is, in turn, a hash with the following structure:

```ruby
{ 
  value: ...,     # the result of calling process on the cell
  row_number: ... # the row number
  col_number: ... # the column number
  error: ...      # the result of calling check on the cell processed value
}
```

Thus, for instance, given the example above:

```ruby
i.table
[ { name: { value: "John", row_number: 1, col_number: 1, errors: nil },
    age:  { value: 30, row_number: 1, col_number: 2, errors: nil } },
  { name: { value: "Jane", row_number: 2, col_number: 1, errors: nil },
    age:  { value: 31, row_number: 2, col_number: 2, errors: nil } } ]
```

## Simplifying the data read

The `Dreader::Util` class provides some functions to simplify and
restructure the hashes built by `dreader`.

More in details:

`Dreader::Util.simplify hash` simplifies the hash passed as input by
removing all information but the value and making the value
accessible directly from the name of the column.

```ruby
Dreader::Util.simplify i.table[0]
{name: "John", age: 30}
```

`Dreader::Util.slice hash, keys` and `Dreader::Util.slice hash,
keys`, where `keys` is an arrays of keys, are respectively used to
select or remove some keys from `hash`.
  
```ruby
Dreader::Util.slice i.table[0], [:age]
{age: 30}
  
Dreader::Util.clean i.table[0], [:age]
{name: "John"}
```
    
Finally, the `Dreader::Util.restructure` method helps building hashes
to create
[ActiveModel](http://api.rubyonrails.org/classes/ActiveModel/Model.html)
objects with nested attributes:

```ruby
hash = {name: "John", surname: "Doe", address: "Unknown", city: "NY" }
   
Dreader::Util.restructure hash, [:name, :surname], :address_attributes, [:address, :city]
{name: "John", surname: "Doe", address_attributes: {address: "Unknonw", city: "NY"}}
```


## Debugging your specification

If you are not sure about what is going on (like I often am when
reading tabular data), you can use the `debug` function, which prints
the current configuration, reads some records from your files, and
shows them to standard output:


```ruby
i.debug
i.debug 40 # read 40 lines (from first_row, if the option is declared)
i.debug 40, filename # like above, but read from filename
```

Another possibility is getting the value of the `@table` variable,
which contains all the data read.

## Known Limitations

At the moment:

- it is not possible to specify column references using header names
  (like Roo does).
- it is not possible to pass options to the file readers.  As a
  consequence tab-separated files must have the `.tsv` extension to be
  correctly parsed.
- some testing wouldn't hurt.

## Known Bugs

No known bugs and an unknown number of unknown bugs.

(See the open issues for the known bugs.)


## Development

After checking out the repo, run `bin/setup` to install dependencies. You can
also run `bin/console` for an interactive prompt that will allow you to
experiment.

To install this gem onto your local machine, run `bundle exec rake
install`. To release a new version, update the version number in `version.rb`,
and then run `bundle exec rake release`, which will create a git tag for the
version, push git commits and tags, and push the `.gem` file to
[rubygems.org](https://rubygems.org).

## Contributing

Bug reports and pull requests are welcome on GitHub at
https://github.com/avillafiorita/dreader.

## License

The gem is available as open source under the terms of the [MIT
License](https://opensource.org/licenses/MIT).
