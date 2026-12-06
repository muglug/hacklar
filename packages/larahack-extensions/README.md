# LaraHack extensions

This package contains features with no PHP Laravel framework counterpart, including durable workflows, workflow testing, custom search integrations, and related application helpers. These APIs retain the `Lara` namespace rather than acquiring misleading `Illuminate` names.

The framework port lives at `../../src/Illuminate`. Its PHP reference and source inventory are pinned in `../../laravel-parity.json`. Extensions are compiled alongside that port by the root Makefile and watched by the development server.

The package currently also contains runtime bridge types and transport helpers used by the framework. Those imports are listed in `bin/laravel-parity --report`; moving files does not establish independence of the two packages. Removing feature-specific imports from the core remains part of the parity migration.
