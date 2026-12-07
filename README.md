# Hacklar

Hacklar is a Laravel-style HTTP and database framework for Hack. It includes application bootstrapping, typed singleton services, middleware, form requests, route model binding, migrations, schema-generated models, queues, durable workflows, and XHP views. The example application exposes JSON endpoints for creating, listing, and fetching users.

```sh
make migrate
make serve
```

```sh
curl -i -H 'Content-Type: application/json' -d \
  '{"id":1,"name":"Ada","email":"ada@example.org"}' http://127.0.0.1:8080/users
curl http://127.0.0.1:8080/users/1
```

See [Getting started](docs/getting-started.md) for requirements and configuration, and the [documentation index](docs/README.md) for everything else.

## Laravel compatibility

PHP Laravel is the compatibility target, and ported classes keep Laravel's names:

- `Illuminate\…` (under `src/Illuminate`) holds ports of `laravel/framework` classes, at the same paths as the PHP source.
- `Laravel\…` (under `src/Laravel`) holds features from Laravel's other first-party code that `laravel/framework` lacks, named after the Laravel Go and Rust packages they follow, such as `Laravel\Search` and `Laravel\Workflow`.
- `HackCompat\…` (under `src/HackCompat`) holds permanent Hack-only APIs. See [its README](src/HackCompat/README.md).
- `Hacklar\…` (in `packages/hacklar-extensions`) holds Hack-only helpers for areas that are still being ported. They may move.

Hacklar differs from PHP Laravel in a few deliberate ways: it uses HHVM's native async MySQL client and PDO SQLite (there is no PostgreSQL driver), XHP views, typed model fields, and whole-row `save()` for existing models. The port is incomplete. [PHP Laravel parity](docs/laravel-parity.md) describes how it is checked.

## Documentation

| Area | Topics | Example code |
| --- | --- | --- |
| Basics | [Getting started](docs/getting-started.md), [application setup](docs/application.md), [routing](docs/routing.md), [requests and validation](docs/requests.md), [views and frontend](docs/frontend.md) | [Application runtime](example/runtime.hack) |
| Database | [Connections and SQL](docs/database.md), [typed queries](docs/queries.md), [models](docs/models.md), [relationships](docs/relationships.md), [schema and migrations](docs/schema.md), [search](docs/search.md) | [Database integration](tests/integration.hack), [search configuration](example/search.hack) |
| Security | [Authentication and authorization](docs/authentication.md), [sessions and cookies](docs/sessions.md), [encryption](docs/encryption.md) | [Account routes](example/accounts.hack) |
| Background work | [Queues](docs/queues.md), [workflows](docs/workflows.md), [console and scheduling](docs/console.md), [events and broadcasting](docs/events-and-broadcasting.md) | [Console commands](example/commands.hack) |
| Services | [Cache and Redis](docs/cache.md), [storage](docs/storage.md), [mail and notifications](docs/mail-and-notifications.md), [HTTP client](docs/http-client.md), [logs and traces](docs/logging.md), [maintenance mode](docs/maintenance.md), [other services](docs/services.md) | [Storage](example/storage.hack), [Slack](example/slack.hack) |

## Acknowledgements

The session implementation draws on [Ted Huffman's authentication code](https://github.com/muglug/tedhuffman.com/blob/HEAD/src/Auth.hack), the page and mail layout structure draws on [mattbrown.dev's article renderer](https://github.com/muglug/mattbrown.dev/blob/HEAD/build/render.hack), and atomic file publication follows [We Are Multicolored](https://github.com/muglug/flags/blob/HEAD/app/flags.hack). Hacklar vendors the [XHP library from Hakana](https://github.com/slackhq/hakana/tree/df4bdbe08cd676387c27d943517800f8e09b99cb/third-party/xhp-lib) under its [MIT license](third-party/xhp-lib/LICENSE). [Laravel Go](https://github.com/laravel/go) and [Laravel Rust](https://github.com/laravel/rust) informed the features under `src/Laravel`.
