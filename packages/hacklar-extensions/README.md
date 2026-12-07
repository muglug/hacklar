# Hacklar extensions

This package contains transitional `Hacklar\…` APIs: runtime bridges and helpers for areas whose `laravel/framework` port is still in progress. Permanent Hack-only APIs belong in `../../src/HackCompat`. Workflows, search, feature flags, Inertia, head tags, Slack actions, tracing, tasks, and social login moved to `../../src/Laravel`.

The framework port lives at `../../src/Illuminate` in the `Illuminate` namespace; this package holds the Hack-only `Hacklar` APIs. Its PHP reference and source inventory are pinned in `../../laravel-parity.json`. Extensions are compiled alongside that port by the root Makefile and watched by the development server.

The package currently also contains runtime bridge types and transport helpers used by the framework. Those imports are listed in `bin/laravel-parity --report`; moving files does not establish independence of the two packages. Removing feature-specific imports from the core remains part of the parity migration.
