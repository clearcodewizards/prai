# PRai

PRai is a Ruby gem for reviewing GitHub pull requests and GitLab merge requests
in CI. It also supports local Git diffs and standard input.

## Keep it simple

Keep this project as simple and clear as possible. Use plain Ruby, descriptive
names, and short examples. Add an option, dependency, or abstraction only
when it solves a concrete problem.

Make PRai easy to add to an existing GitHub Actions or GitLab CI job.
Use the metadata each platform already provides. Keep setup to a short
step with sensible defaults and no required PRai configuration file.
Keep the README short. Show how to use the hosted integrations directly,
without copying PRai files or updating commit hashes.

## Development

- Run the offline suite with `bundle exec rake test`.
- Use `bundle exec bin/prai --help` to check the CLI from this checkout.
- Build the installable gem with `gem build prai.gemspec`.
