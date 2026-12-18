ENV.keys.grep(/\ADO_SPACES_/).each { |name| ENV.delete(name) }
