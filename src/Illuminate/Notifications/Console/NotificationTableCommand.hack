namespace Illuminate\Notifications\Console;

/**
 * Laravel's make:notifications-table command (notifications:table): writes
 * a migration for the notifications table, which the database notification
 * channel writes. Laravel also treats the skeleton's 0001_01_01 migrations
 * as existing; this project has no skeleton migrations.
 */
final class NotificationTableCommand
    extends \Illuminate\Console\MigrationGeneratorCommand {

    <<__Override>>
    protected function names(): vec<string> {
        return vec['make:notifications-table', 'notifications:table'];
    }

    // Get the migration table name.
    <<__Override>>
    protected function migrationTableName(): string {
        return 'notifications';
    }

    // Get the path to the migration stub file.
    <<__Override>>
    protected function migrationStubFile(): string {
        return __DIR__.'/stubs/notifications.stub';
    }
}
