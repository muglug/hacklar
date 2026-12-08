namespace HackCompat\Database;

use namespace Illuminate\Database\Events;

// The events the database console commands dispatch on their typed
// dispatcher, where Laravel's commands use the application dispatcher.
// Migration events go to the migrator's dispatcher instead.
case type DatabaseConsoleEvent = Events\SchemaLoaded
    | Events\SchemaDumped
    | Events\MigrationsPruned
    | Events\DatabaseBusy
    | Events\ModelsPruned
    | Events\ModelPruningStarting
    | Events\ModelPruningFinished;
