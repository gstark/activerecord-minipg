Gem::Specification.new do |s|
  s.name = "activerecord-minipg"
  s.version = "0.1.0"
  s.summary = "Use a minipg .pgdb directory as an Active Record database"
  s.description = "An Active Record adapter that runs PostgreSQL through minipg. " \
    "Each database is a .pgdb directory, and the server starts when Rails connects."
  s.homepage = "https://github.com/gstark/activerecord-minipg"
  s.license = "MIT"
  s.authors = ["Gavin Stark"]
  s.email = ["gavin@gstark.com"]
  s.files = Dir["lib/**/*.rb", "README.md", "LICENSE"]
  s.required_ruby_version = ">= 3.2"
  s.add_dependency "activerecord", ">= 8.0"
  s.add_dependency "pg", ">= 1.1"
end
