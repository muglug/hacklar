namespace Illuminate\Notifications\Console;

/**
 * Laravel's make:notifications-table (alias notifications:table): a
 * migration for the database channel's notifications table, built with a
 * Blueprint as this project's migrations are.
 */
final class NotificationTableCommand
    extends \Illuminate\Console\MigrationGeneratorCommand {
    protected string $description =
        'Create a migration for the notifications table';

    <<__Override>>
    public function getName(): string {
        return 'make:notifications-table';
    }

    <<__Override>>
    protected function commandAliases(): vec<string> {
        return vec['notifications:table'];
    }

    // Get the migration table name.
    protected function migrationTableName(): string {
        return 'notifications';
    }

    // Get the path to the migration stub file.
    protected function migrationStubFile(): string {
        return __DIR__.'/stubs/notifications.stub';
    }
}
