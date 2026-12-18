require "aws-sdk-s3"

ENV.keys.grep(/\ADO_SPACES_/).each { |name| ENV.delete(name) }
