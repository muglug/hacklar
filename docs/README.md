# Hacklar documentation

## Basics

- [Getting started](getting-started.md): requirements, running the example, choosing a database, `.env` files
- [Application setup](application.md): the application builder, service providers, the container, packages
- [Routing](routing.md): routes, groups, resources, middleware, controllers, model binding, URL generation
- [Requests, responses and validation](requests.md): reading input, responses, form requests, Precognition
- [Views and frontend](frontend.md): XHP views, Vite assets, Inertia

## Database

- [Database connections and SQL](database.md): MySQL and SQLite, transactions, raw SQL, replicas, reports
- [Typed queries](queries.md): the query builder, pagination, scopes, soft deletes
- [Models](models.md): attributes, casts, accessors, saving, model events
- [Relationships](relationships.md): eager loading, many-to-many, aggregates, polymorphic relations
- [Schema, migrations and seeding](schema.md): schema snapshots, model generation, migrations, seeders
- [Search](search.md): text, semantic, hybrid and external-engine search

## Security

- [Authentication and authorization](authentication.md): sign-in, account recovery, guards, tokens, social login, gates, rate limiting
- [Sessions and cookies](sessions.md): session drivers, cookie settings, blocking, encrypted cookies
- [Encryption](encryption.md): application keys, key rotation, encrypted model columns

## Background work

- [Queues and jobs](queues.md): workers, connections, dispatching, job policies, chains and batches
- [Durable workflows](workflows.md): steps, signals, inboxes, tokens, workflow stores
- [Console commands and scheduling](console.md): commands, prompts, scaffolding, the scheduler
- [Events and broadcasting](events-and-broadcasting.md): typed events, queued listeners, SSE, Reverb and Pusher

## Services

- [Cache, Redis and locks](cache.md)
- [File storage](storage.md): local and S3 disks, temporary URLs, uploads
- [Mail and notifications](mail-and-notifications.md): mail transports, notifications, Slack
- [HTTP client](http-client.md): pending requests, fakes, pools, streaming, retries
- [Logs and traces](logging.md)
- [Maintenance mode](maintenance.md)
- [Other services](services.md): concurrent tasks, processes, feature flags, the clock

## Laravel compatibility

- [PHP Laravel parity](laravel-parity.md): how the port is checked against `laravel/framework`
