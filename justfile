# Install the toolchain this repo needs (CI runs this before `ci`)
setup:
    bundle install

# Run the full test suite (matches CI)
test:
    bundle exec rake test

bundle-update *ARGS:
    bundle update {{ ARGS }}

# The full local CI equivalent: what CI runs and what the pre-push hook runs, no more and no less
ci: lint convert test

# Lint the README (CI "Check Syntax": mdl --style style.rb via check_readme.sh)
lint:
    sh check_readme.sh

# Regenerate schema artifacts from README (CI "Convert" steps)
convert:
    bundle exec ruby converter.rb
    bundle exec ruby convert_to_schema.rb
