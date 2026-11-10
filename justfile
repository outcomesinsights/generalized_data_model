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

# Lint README.md, wide.md and etl.md (mdl --style style.rb via check_readme.sh)
lint:
    sh check_readme.sh

# Regenerate schema artifacts from README
convert:
    bundle exec ruby converter.rb
    bundle exec ruby convert_to_schema.rb
    bundle exec ruby bin/gdm_schema_docs build

# Publish gdm_schema_docs.json and its JSON Schema to /mnt/samba/data/reference/gdm_documentation/<YYYYmmdd>/<HHMMSS>/ (GDM_DOCS_PUBLISH_ROOT overrides the root). Refuses when README.md, wide.md or etl.md differs from HEAD. Logs to claude_stuff/publish-<timestamp>.log
publish-docs:
    bundle exec ruby bin/gdm_schema_docs publish
