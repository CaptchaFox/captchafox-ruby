# Development

## Requirements

Ruby 3.3 or later with the gems it bundles, `rake` and `minitest`; nothing else, and no Bundler.

## Build

```bash
rake build
```

writes the gem to `pkg/`.

## Test

| Command | Runs |
|---|---|
| `rake test` | The tests against a local siteverify server, with warnings enabled, including every case of `test/__fixtures__/siteverify-cases.json`, and the check that the library needs only what Ruby ships at runtime. A warning of the library fails them. Needs no network. CI runs them on Ruby 3.3, 3.4 and 4.0, and on Ruby 3.3 with json 2.12.2, 2.18.2, 2.21.2 and 3.2.0, for every push to `main` and every pull request. Set `JSON_VERSION` to run them with another installed version of json, such as `JSON_VERSION=2.12.2 rake test`. |
| `rake test:live` | The test against `https://api.captchafox.com/siteverify` with the public test keys. Needs the network. |
