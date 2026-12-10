# Roadmap

What's planned, roughly in order. rails-preflight stays read-only and static: it reads the app and never changes or runs it.

## Planned

- [x] Link each upgrade step to its RailsDiff and remind to run `bin/rails app:update`
- [x] Detect a dual-boot setup (`Gemfile.next`, `next_rails`) and whether CI runs both Gemfiles
- [x] Warn when `.ruby-version`, the Dockerfile and CI config disagree on Ruby
- [ ] Check a Ruby upgrade on its own, such as 3.4 to 4.0: gems that cap Ruby, and default gems Ruby moved out that the Gemfile doesn't list
- [ ] Say which version to bump a gem to when it caps an upgrade step
- [x] Flag secrets committed in config YAML, by file and key, never the value
- [ ] List monkeypatches on Rails and gem classes, which need rechecking on every step
- [ ] Explain the framework defaults each step adds to `load_defaults`, which are safe to flip and which can't be rolled back
- [ ] More deprecation rules for each Rails release
- [ ] Read `db/structure.sql`, not only `db/schema.rb`
- [ ] Read an existing SimpleCov result and point out findings in files the tests barely cover
- [ ] Say whether CI runs the tests, and how many test files there are next to app files, when there's no SimpleCov result
- [ ] `--version`

## Not planned

- Automatic fixes or code rewriting
- Running the app or its tests
- Time estimates

Ideas and requests are welcome in [issues](https://github.com/aslam/rails-preflight/issues).
